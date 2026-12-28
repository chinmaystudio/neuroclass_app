import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';

void main() {
  late SupabaseClient sdk;
  setUp(
    () => sdk = SupabaseClient(
      'https://synthetic.invalid',
      'public-test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ),
  );
  tearDown(() => sdk.dispose());
  NeuroApi testApi(
    http.Client transport, {
    SessionReader? session,
    Duration? timeout,
  }) => NeuroApi.withAccess(
    sdk,
    baseUrl: 'https://api.synthetic.invalid',
    transport: transport,
    timeout: timeout ?? const Duration(seconds: 1),
    session:
        session ??
        (force) async =>
            (userId: 'synthetic-student', token: 'synthetic-test-token'),
  );
  test('uses same-origin authenticated JSON with encoded query and no redirect following', () async {
    var count = 0;
    final a = testApi(
      MockClient((r) async {
        count++;
        expect(r.url.origin, 'https://api.synthetic.invalid');
        expect(r.url.queryParameters, {'class': 'A and B'});
        expect(r.headers['authorization'], 'Bearer synthetic-test-token');
        expect(r.followRedirects, isFalse);
        return http.Response('{"items":[1]}', 200);
      }),
    );
    expect(await a.get('/api/v1/tests', query: {'class': 'A and B'}), {
      'items': [1],
    });
    expect(count, 1);
  });
  test('rejects foreign URLs, encoded origin escapes and fragments before transport', () async {
    expect(
      () => NeuroApi(sdk, baseUrl: 'https://outside.synthetic.invalid'),
      throwsFormatException,
    );
    final a = testApi(
      MockClient((r) async => throw StateError('transport was used')),
    );
    for (final path in [
      'https://other.invalid/api/v1',
      '//other.invalid/api/v1',
      '/api/../../private',
      '/api/x#frag',
      '/api/x%2Fy',
    ]) {
      await expectLater(a.get(path), throwsA(isA<ApiException>()));
    }
  });
  test('refreshes and retries an unauthorized GET once, never as a different account', () async {
    var attempts = 0, refreshes = 0;
    final a = testApi(
      MockClient((r) async {
        attempts++;
        return r.headers['authorization'] == 'Bearer new'
            ? http.Response('{"ok":true}', 200)
            : http.Response('{}', 401);
      }),
      session: (fresh) async {
        if (fresh) refreshes++;
        return (userId: 'one', token: fresh ? 'new' : 'old');
      },
    );
    expect(await a.get('/api/v1/rows'), {'ok': true});
    expect(attempts, 2);
    expect(refreshes, 1);
    attempts = 0;
    final changed = testApi(
      MockClient((r) async {
        attempts++;
        return http.Response('{}', 401);
      }),
      session: (fresh) async =>
          (userId: fresh ? 'different' : 'original', token: 'fixture-token'),
    );
    await expectLater(
      changed.get('/api/v1/rows'),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'session_changed'),
      ),
    );
    expect(attempts, 1);
  });
  test('does not replay a write, leak a token in an error, or follow an upload redirect', () async {
    for (final status in [307, 400, 401, 503]) {
      var count = 0;
      final a = testApi(
        MockClient((r) async {
          count++;
          return http.Response(
            jsonEncode({'error': 'Bearer synthetic-test-token'}),
            status,
          );
        }),
      );
      await expectLater(
        a.post('/api/v1/submit', body: {'answer': 'fixture'}),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', status)
              .having(
                (e) => e.toString(),
                'message',
                isNot(contains('synthetic-test-token')),
              ),
        ),
      );
      expect(count, 1);
    }
  });
  test('treats a timed-out write as unconfirmed without replay', () async {
    var n = 0;
    final a = testApi(
      MockClient((_) async {
        n++;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        return http.Response('{}', 200);
      }),
      timeout: const Duration(milliseconds: 10),
    );
    await expectLater(
      a.put('/api/v1/answers', body: {'revision': 1}),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'timeout')),
    );
    expect(n, 1);
  });
  test(
    'passes repeated multipart fields, MIME type and empty responses',
    () async {
      final a = testApi(
        MockClient((req) async {
          expect(
            req.headers['content-type'],
            startsWith('multipart/form-data;'),
          );
          expect(req.body, contains('name="sample"'));
          expect(req.body, contains('filename="face.jpg"'));
          expect(req.body, contains('image/jpeg'));
          expect(req.headers['authorization'], isNotNull);
          expect(req.body, contains('registration_session_id'));
          return http.Response('', 204);
        }),
      );
      expect(
        await a.multipart(
          '/api/students/face-registration',
          fields: {'registration_session_id': 'fixture'},
          files: [
            http.MultipartFile.fromBytes(
              'sample',
              [1, 2],
              filename: 'face.jpg',
              contentType: http.MediaType('image', 'jpeg'),
            ),
          ],
        ),
        isNull,
      );
    },
  );
  test('workspace API refuses stale callbacks after account switch', () async {
    var current = 'fixture-a';
    var sends = 0;
    final root = testApi(
      MockClient((r) async {
        sends++;
        return http.Response('{}', 200);
      }),
      session: (_) async => (userId: current, token: 'fixture-token'),
    );
    final oldWorkspace = root.forUser('fixture-a');
    await oldWorkspace.get('/api/v1/tests');
    expect(sends, 1);
    current = 'fixture-b';
    await expectLater(
      oldWorkspace.put(
        '/api/v1/attempts/old/answers/one',
        body: {'response': 'private fixture'},
      ),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'session_changed'),
      ),
    );
    expect(sends, 1);
    expect(oldWorkspace.workspaceUserId, 'fixture-a');
    expect(() => oldWorkspace.client, throwsA(isA<ApiException>()));
    expect(
      () => oldWorkspace.forUser('fixture-b'),
      throwsA(isA<ApiException>()),
    );
    await root.forUser('fixture-b').get('/api/v1/tests');
    expect(sends, 2);
  });
}
