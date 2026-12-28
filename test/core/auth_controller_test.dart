import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:neuroclassmobile/core/auth_controller.dart';

User fakeUser(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {'role': 'teacher'},
  aud: 'authenticated',
  createdAt: '2026-01-01T00:00:00Z',
);

class FakeAuth implements NeuroAuthGateway {
  @override
  User? user;
  final controller = StreamController<User?>.broadcast();
  @override
  Stream<User?> get changes => controller.stream;
  Map<String, dynamic>? row;
  bool fail = false;
  int profileReads = 0;
  int signupCalls = 0, googleCalls = 0, chooseCalls = 0;
  Completer<Map<String, dynamic>?>? delayed;
  @override
  Future<Map<String, dynamic>?> profile(String uid) async {
    profileReads++;
    if (fail) throw StateError('synthetic profile failure');
    final d = delayed;
    if (d != null) {
      delayed = null;
      return d.future;
    }
    return row;
  }

  @override
  Future<void> login(String email, String password) async {
    user = fakeUser('u1');
  }

  @override
  Future<bool> signup(
    String email,
    String password,
    String role,
    String name,
  ) async {
    signupCalls++;
    return true;
  }

  @override
  Future<void> selectRole(String role) async {
    chooseCalls++;
    row = {'role': 'student', 'role_chosen_at': 'confirmed'};
  }

  @override
  Future<void> google(String redirect) async {
    googleCalls++;
  }

  @override
  Future<void> logout() async {
    user = null;
  }

  @override
  void dispose() {
    controller.close();
  }
}

void main() {
  test(
    'ignores client role metadata, fails closed on role errors then retries',
    () async {
      final source = FakeAuth()
        ..user = fakeUser('u1')
        ..row = {'role': 'student', 'role_chosen_at': 'confirmed'};
      final c = AuthController.withGateway(source);
      addTearDown(c.dispose);
      await c.initialize();
      expect(c.phase, AuthPhase.signedIn);
      expect(c.role, 'student');
      source.fail = true;
      await c.refresh();
      expect(c.phase, AuthPhase.error);
      expect(c.role, isNull);
      source.fail = false;
      source.row = {'role': 'teacher', 'role_chosen_at': null};
      await c.refresh();
      expect(c.phase, AuthPhase.needsRole);
      expect(c.role, isNull);
      await expectLater(
        c.chooseRole('teacher', consent: false),
        throwsA(isA<AuthActionException>()),
      );
      expect(source.chooseCalls, 0);
      await c.chooseRole('teacher', consent: true);
      expect(c.role, 'student'); // RPC decides, not the tapped role.
    },
  );
  testWidgets(
    'token refresh leaves the same exam editor mounted; account switches do not',
    (tester) async {
      final src = FakeAuth()
        ..user = fakeUser('a')
        ..row = {'role': 'student', 'role_chosen_at': 'confirmed'};
      final c = AuthController.withGateway(src);
      addTearDown(c.dispose);
      await c.initialize();
      await tester.pumpWidget(
        MaterialApp(
          home: AnimatedBuilder(
            animation: c,
            builder: (context, child) => Scaffold(
              body: c.phase == AuthPhase.signedIn
                  ? TextField(key: ValueKey(c.user!.id))
                  : const Text('Loading role'),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'unsent synthetic draft');
      final firstReads = src.profileReads;
      src.controller.add(src.user);
      await tester.pump();
      await tester.pump();
      expect(src.profileReads, firstReads);
      expect(find.text('unsent synthetic draft'), findsOneWidget);
      final d = Completer<Map<String, dynamic>?>();
      src.delayed = d;
      final refreshing = c.refresh();
      await tester.pump();
      expect(c.phase, AuthPhase.signedIn);
      expect(find.text('unsent synthetic draft'), findsOneWidget);
      d.complete({'role': 'student', 'role_chosen_at': 'confirmed'});
      await refreshing;
      await tester.pump();
      expect(find.text('unsent synthetic draft'), findsOneWidget);
      final changed = Completer<Map<String, dynamic>?>();
      src.user = fakeUser('b');
      src.delayed = changed;
      final switching = c.refresh();
      await tester.pump();
      expect(c.phase, AuthPhase.loading);
      expect(c.role, isNull);
      expect(find.byType(TextField), findsNothing);
      changed.complete({'role': 'teacher', 'role_chosen_at': 'confirmed'});
      await switching;
      await tester.pump();
      expect(c.role, 'teacher');
      expect(find.text('unsent synthetic draft'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  test(
    'late profile completion cannot restore a signed-out identity',
    () async {
      final source = FakeAuth()..user = fakeUser('u1');
      final c = AuthController.withGateway(source);
      addTearDown(c.dispose);
      final delayed = Completer<Map<String, dynamic>?>();
      source.delayed = delayed;
      final first = c.initialize();
      await Future<void>.delayed(Duration.zero);
      await c.signOut();
      delayed.complete({'role': 'teacher', 'role_chosen_at': 'confirmed'});
      await first;
      expect(c.phase, AuthPhase.signedOut);
      expect(c.user, isNull);
      expect(c.role, isNull);
    },
  );
  test('requires consent and preserves email verification states', () async {
    final src = FakeAuth();
    final a = AuthController.withGateway(src);
    addTearDown(a.dispose);
    await a.initialize();
    await expectLater(
      a.signUp(
        'a@example.test',
        'long-synthetic-password',
        role: 'student',
        consent: false,
      ),
      throwsA(isA<AuthActionException>()),
    );
    expect(src.signupCalls, 0);
    expect(
      await a.signUp(
        'a@example.test',
        'long-synthetic-password',
        role: 'student',
        consent: true,
      ),
      isTrue,
    );
    expect(a.phase, AuthPhase.signedOut);
    expect(a.notice, contains('confirm'));
    expect(a.googleEnabled, isFalse);
    await expectLater(
      a.signInWithGoogle(consent: true),
      throwsA(isA<AuthActionException>()),
    );
    expect(src.googleCalls, 0);
  });
  test('enables an explicit redirect only, enforces consent, and validates callback destination', () async {
    final src = FakeAuth();
    final c = AuthController.withGateway(
      src,
      googleRedirectUrl: 'neuroclass://auth/callback',
    );
    addTearDown(c.dispose);
    await c.initialize();
    expect(c.googleEnabled, isTrue);
    await expectLater(
      c.signInWithGoogle(consent: false),
      throwsA(isA<AuthActionException>()),
    );
    expect(src.googleCalls, 0);
    await c.signInWithGoogle(consent: true);
    expect(src.googleCalls, 1);
    expect(
      matchesNeuroOAuthCallback(
        Uri.parse('neuroclass://auth/callback?code=test'),
        'neuroclass://auth/callback',
      ),
      isTrue,
    );
    for (final u in [
      'neuroclass://other/callback?code=t',
      'neuroclass://auth/else?code=t',
      'neuroclass://auth/callback#access_token=fake',
      'https://auth/callback?code=t',
      'neuroclass://auth/callback?code=t&access_token=fake',
    ]) {
      expect(
        matchesNeuroOAuthCallback(Uri.parse(u), 'neuroclass://auth/callback'),
        isFalse,
      );
    }
  });
}
