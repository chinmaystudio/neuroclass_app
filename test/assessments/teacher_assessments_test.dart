import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/features/assessments/assessment_screen.dart';

void main() {
  late SupabaseClient sdk;
  setUp(
    () => sdk = SupabaseClient(
      'https://synthetic.invalid',
      'public-fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ),
  );
  tearDown(() => sdk.dispose());
  NeuroApi client(Future<http.Response> Function(http.Request) h) =>
      NeuroApi.withAccess(
        sdk,
        transport: MockClient(h),
        baseUrl: 'https://api.synthetic.invalid',
        session: (_) async => (userId: 'fixture-id', token: 'fixture-token'),
      );
  http.Response ok(Object value) => http.Response(
    jsonEncode(value),
    200,
    headers: {'content-type': 'application/json'},
  );
  testWidgets(
    'teacher can create a draft using the documented route without publishing it',
    (t) async {
      await t.binding.setSurfaceSize(const Size(680, 2400));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final calls = <String>[];
      dynamic made;
      final api = client((r) async {
        final k = '${r.method} ${r.url.path}';
        calls.add(k);
        if (k == 'GET /api/v1/classrooms/c/tests') {
          return ok({'role': 'teacher', 'tests': []});
        }
        if (k == 'POST /api/v1/classrooms/c/tests') {
          made = jsonDecode(r.body);
          return ok({'id': 'new-test'});
        }
        if (k == 'GET /api/v1/tests/new-test') {
          return ok({
            ...made as Map,
            'id': 'new-test',
            'status': 'draft',
            'questionsLocked': false,
            'questions': [],
          });
        }
        throw StateError('Unexpected request $k');
      });
      await t.pumpWidget(
        MaterialApp(
          home: AssessmentScreen(api: api, classroomId: 'c', isTeacher: true),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Create a test'));
      await t.pumpAndSettle();
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Test title',
      );
      await t.enterText(title, 'Fixture exam');
      await t.tap(find.text('Exam security'));
      await t.pumpAndSettle();
      await t.tap(find.text('Warn and continue'));
      await t.pumpAndSettle();
      await t.tap(find.text('Auto-submit the exam').last);
      await t.pumpAndSettle();
      expect(find.textContaining('first recorded exit'), findsOneWidget);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(made['title'], 'Fixture exam');
      expect(made['durationMinutes'], 45);
      expect(made['security']['requireFullscreen'], true);
      expect(made['security']['fullscreenExitPolicy'], 'auto_submit');
      expect(calls.where((e) => e.startsWith('POST')), [
        'POST /api/v1/classrooms/c/tests',
      ]);
      await t.pumpWidget(const SizedBox());
      api.dispose();
    },
  );
  testWidgets(
    'protected exam offers a web handoff and does not start an attempt just by opening a classroom',
    (t) async {
      int writes = 0;
      final api = client((r) async {
        if (r.method != 'GET') writes++;
        return ok({
          'role': 'student',
          'tests': [
            {
              'id': 't',
              'title': 'Supervised exam',
              'availability': 'active',
              'canStart': true,
              'durationMinutes': 20,
              'totalMarks': 5,
              'proctored': true,
              'requirements': {
                'camera': true,
                'identity': true,
                'fullscreen': true,
              },
            },
          ],
        });
      });
      await t.pumpWidget(
        MaterialApp(
          home: AssessmentScreen(api: api, classroomId: 'c', isTeacher: false),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Open browser exam'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
      expect(writes, 0);
      await t.pumpWidget(const SizedBox());
      api.dispose();
    },
  );
}
