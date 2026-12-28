import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/core/auth_controller.dart';
import 'package:neuroclassmobile/core/mobile_oauth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_controller_test.dart' show FakeAuth;

class MemoryPkce extends GotrueAsyncStorage {
  final values = <String, String>{};
  bool failRemove = false;
  @override
  Future<String?> getItem({required String key}) async => values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    if (failRemove) throw StateError('fixture storage error');
    values.remove(key);
  }
}

Uri callback([String code = 'fixture-code']) =>
    Uri.parse('$mobileOAuthCallback?code=$code');

void main() {
  test('rejects ambiguous, token-bearing, and wrong destination URLs', () {
    expect(matchesNeuroOAuthCallback(callback(), mobileOAuthCallback), isTrue);
    for (final url in [
      '$mobileOAuthCallback?code=a&code=b',
      '$mobileOAuthCallback?code=a&error=denied',
      '$mobileOAuthCallback?code=a&id_token=x',
      '$mobileOAuthCallback?code=a&refresh_token=x',
      '$mobileOAuthCallback?code=',
      '$mobileOAuthCallback?code=a#token=x',
      'neuroclass://auth:99/callback?code=a',
      'neuroclass://other/callback?code=a',
      '$mobileOAuthCallback?error=denied&error_description=retry',
    ]) {
      expect(
        matchesNeuroOAuthCallback(Uri.parse(url), mobileOAuthCallback),
        url.contains('error_description=retry') ? isTrue : isFalse,
        reason: url,
      );
    }
  });

  test('no pending flow means no callback exchange; cancellation invalidates late links', () async {
    final storage = MemoryPkce();
    var exchanges = 0, cleared = 0;
    final flow = MobileOAuthFlow(
      storage: storage,
      hasSession: () => false,
      exchange: (_) async {
        exchanges++;
      },
      clearVerifier: () async {
        cleared++;
      },
    );
    addTearDown(flow.dispose);
    await flow.restore();
    await flow.handle(callback());
    expect(exchanges, 0);
    await flow.begin(() async {});
    expect(flow.canCancel, isTrue);
    expect(storage.values.containsKey(MobileOAuthFlow.marker), isTrue);
    await flow.cancel();
    expect(flow.active, isFalse);
    expect(storage.values, isEmpty);
    expect(cleared, 2);
    await flow.handle(callback());
    expect(exchanges, 0);
  });

  test('a fast callback is buffered until launch settles; duplicate exchange and cancellation blocked', () async {
    final storage = MemoryPkce();
    final launch = Completer<void>();
    final exchanged = Completer<void>();
    var calls = 0;
    final flow = MobileOAuthFlow(
      storage: storage,
      hasSession: () => false,
      exchange: (_) {
        calls++;
        return exchanged.future;
      },
      clearVerifier: () async {},
    );
    addTearDown(flow.dispose);
    final start = flow.begin(() => launch.future);
    await Future<void>.delayed(Duration.zero);
    await flow.handle(callback());
    expect(calls, 0);
    expect(flow.canCancel, isFalse);
    launch.complete();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    expect(flow.phase, MobileOAuthPhase.exchanging);
    await flow.handle(callback());
    await flow.cancel();
    expect(calls, 1);
    expect(flow.active, isTrue);
    exchanged.complete();
    await start;
    expect(flow.active, isFalse);
    expect(storage.values, isEmpty);
  });

  test(
    'cold start accepts only a fresh marker with no existing session',
    () async {
      final storage = MemoryPkce();
      var now = DateTime.utc(2026, 12, 29);
      var signedIn = false, calls = 0;
      MobileOAuthFlow make() => MobileOAuthFlow(
        storage: storage,
        hasSession: () => signedIn,
        exchange: (_) async {
          calls++;
        },
        clearVerifier: () async {},
        now: () => now,
      );
      final first = make();
      await first.begin(() async {});
      first.dispose();
      final second = make();
      addTearDown(second.dispose);
      await second.restore();
      await second.handle(callback());
      expect(calls, 1);
      await second.begin(() async {});
      now = now.add(const Duration(minutes: 11));
      final expired = make();
      addTearDown(expired.dispose);
      await expired.restore();
      await expired.handle(callback());
      expect(calls, 1);
      await expired.begin(() async {});
      signedIn = true;
      await expired.handle(callback());
      expect(calls, 1);
      expect(expired.active, isFalse);
    },
  );

  test(
    'provider failure is sanitized and broken cleanup fails closed',
    () async {
      final storage = MemoryPkce();
      var clears = 0;
      final flow = MobileOAuthFlow(
        storage: storage,
        hasSession: () => false,
        exchange: (_) async {
          throw StateError('fixture-secret');
        },
        clearVerifier: () async {
          clears++;
        },
      );
      addTearDown(flow.dispose);
      await flow.begin(() async {});
      await flow.handle(callback());
      expect(flow.error, contains('could not be confirmed'));
      expect(flow.error, isNot(contains('fixture-secret')));
      expect(flow.active, isFalse);
      await flow.begin(() async {});
      storage.failRemove = true;
      await flow.cancel();
      expect(flow.phase, MobileOAuthPhase.blocked);
      expect(
        clears,
        2,
      ); // Verifier deletion attempted even if marker deletion failed.
      await expectLater(flow.begin(() async {}), throwsStateError);
    },
  );

  test('controller forbids password/signup while browser flow pending; explicit cancellation permits retry', () async {
    final src = FakeAuth();
    final flow = MobileOAuthFlow(
      storage: MemoryPkce(),
      hasSession: () => src.user != null,
      exchange: (_) async {},
      clearVerifier: () async {},
    );
    final auth = AuthController.withGateway(
      src,
      googleRedirectUrl: mobileOAuthCallback,
      oauthFlow: flow,
    );
    addTearDown(() {
      auth.dispose();
      flow.dispose();
    });
    await auth.initialize();
    await auth.signInWithGoogle(consent: true);
    expect(auth.googlePending, isTrue);
    await expectLater(
      auth.signIn('fixture@example.invalid', 'fixture'),
      throwsA(isA<AuthActionException>()),
    );
    await expectLater(
      auth.signInWithGoogle(consent: true),
      throwsA(isA<AuthActionException>()),
    );
    expect(src.googleCalls, 1);
    await auth.cancelGoogle();
    expect(auth.googlePending, isFalse);
    expect(auth.notice, isNull);
    expect(auth.googleError, contains('cancelled'));
    await auth.signInWithGoogle(consent: true);
    expect(src.googleCalls, 2);
  });
  test(
    'pinned GoTrue SDK generates and exchanges PKCE against a mocked service',
    () async {
      final storage = MemoryPkce();
      const key = 'supabase.auth.token-code-verifier';
      var calls = 0;
      String encode(Object value) =>
          base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
      final token =
          '${encode({'alg': 'none'})}.${encode({'exp': 2000000000})}.fixture';
      final sdk = SupabaseClient(
        'https://synthetic.invalid',
        'fixture-public',
        httpClient: MockClient((req) async {
          calls++;
          expect(req.url.host, 'synthetic.invalid');
          expect(req.url.path, '/auth/v1/token');
          expect(req.url.queryParameters['grant_type'], 'pkce');
          final body = jsonDecode(req.body) as Map;
          expect(body['auth_code'], 'fixture-code');
          expect(body['code_verifier'], storage.values[key]!.split('/').first);
          return http.Response(
            jsonEncode({
              'access_token': token,
              'refresh_token': 'fixture-refresh',
              'token_type': 'bearer',
              'expires_in': 3600,
              'user': {
                'id': 'fixture-user',
                'aud': 'authenticated',
                'app_metadata': {'provider': 'google'},
                'user_metadata': {},
                'created_at': '2026-01-01T00:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
        authOptions: AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.pkce,
          pkceAsyncStorage: storage,
        ),
      );
      final flow = MobileOAuthFlow(
        storage: storage,
        hasSession: () => sdk.auth.currentSession != null,
        exchange: (code) async {
          await sdk.auth.exchangeCodeForSession(code);
        },
        clearVerifier: () => storage.removeItem(key: key),
      );
      addTearDown(() {
        flow.dispose();
        sdk.dispose();
      });
      await flow.begin(() async {
        final response = await sdk.auth.getOAuthSignInUrl(
          provider: OAuthProvider.google,
          redirectTo: mobileOAuthCallback,
        );
        final query = Uri.parse(response.url).queryParameters;
        expect(query['redirect_to'], mobileOAuthCallback);
        expect(query['code_challenge_method'], 's256');
        expect(query['code_challenge'], isNotEmpty);
        expect(storage.values[key], isNotEmpty);
        expect(query.containsKey('code_verifier'), isFalse);
        expect(calls, 0);
      });
      await flow.handle(callback());
      expect(calls, 1);
      expect(sdk.auth.currentUser?.id, 'fixture-user');
      expect(flow.active, isFalse);
      expect(storage.values, isEmpty);
      await flow.handle(callback());
      expect(calls, 1);
    },
  );
}
