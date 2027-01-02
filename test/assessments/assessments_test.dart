import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:neuroclassmobile/features/assessments/assessment_data.dart';
import 'package:neuroclassmobile/features/assessments/assessment_screen.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';

void main() {
  test('browser policies route to web before starting a timed attempt', () {
    expect(
      nativeListEligible({
        'proctored': false,
        'requirements': {
          'browserOnly': true,
          'camera': false,
          'identity': false,
          'fullscreen': false,
        },
      }),
      isFalse,
    );
  });
  test(
    'native assessment eligibility fails closed for explicit desktop modes',
    () {
      for (final mode in ['app_offline', 'wifi_offline', 'unknown']) {
        expect(
          nativeListEligible({
            'proctored': false,
            'requirements': {
              'desktopMode': mode,
              'camera': false,
              'identity': false,
              'fullscreen': false,
            },
          }),
          isFalse,
        );
        expect(
          nativeExamEligible({
            'test': {
              'security': {
                'desktopMode': mode,
                'requireCamera': false,
                'requireIdentityVerification': false,
                'requireFullscreen': false,
                'liveProctoring': false,
                'blockClipboard': false,
                'tabSwitchDetection': false,
              },
            },
          }),
          isFalse,
        );
      }
    },
  );
  test('receipts bind saved revisions to the current attempt', () {
    final saved = {'q1': 3};
    expect(receiptRevisions({'revisions': saved}, 'a'), saved);
    expect(receiptRevisions({'answerRevisions': saved}, 'a'), saved);
    expect(
      receiptRevisions({'attemptId': 'b', 'revisions': saved}, 'a'),
      isNull,
    );
    expect(receiptRevisions({}, 'a'), isNull);
    expect(
      receiptRevisions({
        'revisions': {'q1': -1},
      }, 'a'),
      isNull,
    );
  });
  test('unknown or monitored assessment policies are never eligible for native execution', () {
    expect(
      nativeListEligible({
        'proctored': false,
        'requirements': {
          'camera': false,
          'identity': false,
          'fullscreen': false,
        },
      }),
      isTrue,
    );
    expect(nativeListEligible({'proctored': false}), isFalse);
    final sec = {
      for (final k in [
        'requireCamera',
        'requireIdentityVerification',
        'requireFullscreen',
        'liveProctoring',
        'blockClipboard',
        'tabSwitchDetection',
      ])
        k: false,
    };
    expect(
      nativeExamEligible({
        'test': {'security': sec},
      }),
      isTrue,
    );
    for (final key in sec.keys) {
      expect(
        nativeExamEligible({
          'test': {
            'security': {...sec, key: true},
          },
        }),
        isFalse,
      );
    }
  });
  test('all supported question models and editor validation', () {
    expect(questionTypes.length, 9);
    for (final t in questionTypes.keys) {
      final q = newQuestion(t)..['prompt'] = 'Synthetic';
      if (t == 'mcq' || t == 'multiple_select') {
        q['options'] = [
          {'text': 'A', 'isCorrect': true},
          {'text': 'B', 'isCorrect': false},
        ];
      }
      if (t == 'short_answer' || t == 'fill_blank') {
        q['acceptedAnswers'] = ['x'];
      }
      if (t == 'numerical') q['numericAnswer'] = 0;
      if (t == 'coding') {
        q['testCases'] = [
          {'input': '', 'expectedOutput': '', 'weight': 1, 'isHidden': false},
        ];
      }
      expect(questionProblem(q), isNull, reason: t);
      expect(questionPayload(q)['type'], t);
    }
    final q = aiCandidate({
      'question': 'Choose',
      'options': ['A', 'B'],
      'correctAnswer': 'unmatched',
    });
    expect(questionProblem(q), isNotNull); // Never invent an answer key.
  });
  test('resumes at server revision, serializes concurrent edits, checks acknowledgements', () async {
    final gate = Completer<void>();
    final calls = <ExamMap>[];
    final q = NativeAnswerQueue((id, p) async {
      calls.add(p);
      if (calls.length == 1) await gate.future;
      return {'saved': true, 'revision': p['revision']};
    });
    q.seed({
      'a': {
        'revision': 5,
        'response': {'text': 'old'},
      },
    });
    q.edit('a', {'text': 'first'});
    final a = q.flush();
    q.edit('a', {'text': 'second'});
    final b = q.flush();
    gate.complete();
    await Future.wait([a, b]);
    expect(calls.map((c) => c['revision']), [6, 7]);
    expect(calls.map((c) => c['baseRevision']), [5, 6]);
    expect(q.pending, isEmpty);
    expect(
      q.agreesWith({
        'a': {
          'revision': 7,
          'response': {'text': 'second'},
        },
      }),
      isTrue,
    );
    expect(
      q.agreesWith({
        'a': {
          'revision': 8,
          'response': {'text': 'second'},
        },
      }),
      isFalse,
    );
  });
  test('a stale response never clears edits; encrypted cache reconciles conflicts explicitly', () async {
    final q = NativeAnswerQueue(
      (id, p) async => {'saved': false, 'stale': true, 'revision': 9},
    );
    q.seed({
      'a': {
        'revision': 5,
        'response': {'text': 'old'},
      },
    });
    q.edit('a', {'text': 'mine'});
    await expectLater(q.flush(), throwsStateError);
    expect(q.pending.containsKey('a'), isTrue);
    final r = NativeAnswerQueue(
      (id, p) async => {'saved': true, 'revision': p['revision']},
    );
    r.seed({
      'a': {
        'revision': 9,
        'response': {'text': 'other'},
      },
    });
    r.restore(q.snapshot());
    expect(r.conflicts.containsKey('a'), isTrue);
    await expectLater(r.flush(), throwsStateError);
    r.resolve('a', false);
    expect(r.pending, isEmpty);
    expect(r.answers['a']?['response'], {'text': 'other'});
  });
  // The SDK starts a real isolate. Construct and dispose it outside the
  // widget binding's simulated clock, just as the production app does.
  late SupabaseClient sdk;
  setUp(() {
    sdk = SupabaseClient(
      'https://synthetic.invalid',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDown(() => sdk.dispose());
  for (final saveFails in [false, true]) {
    testWidgets(
      saveFails
          ? 'unacknowledged answers never trigger submission or a success receipt'
          : 'native exam entry uses exact routes, acknowledged save and confirmed submission',
      (tester) async {
        final calls = <String>[];
        final saved = <String, dynamic>{};
        final deadline = DateTime.now().toUtc().add(const Duration(hours: 1));
        ExamMap attempt() => {
          'attempt': {
            'id': 'a',
            'status': 'in_progress',
            'expiresAt': deadline.toIso8601String(),
          },
          'test': {
            'title': 'Synthetic text test',
            'allowBackNavigation': true,
            'security': {
              for (final k in [
                'requireCamera',
                'requireIdentityVerification',
                'requireFullscreen',
                'liveProctoring',
                'blockClipboard',
                'tabSwitchDetection',
              ])
                k: false,
            },
          },
          'serverTime': DateTime.now().toUtc().toIso8601String(),
          'questions': [
            {
              'id': 'q',
              'type': 'short_answer',
              'prompt': 'Write a color',
              'marks': 1,
            },
          ],
          'answers': saved,
        };
        final api = NeuroApi.withAccess(
          sdk,
          session: (_) async => (userId: 'fixture', token: 'fixture'),
          baseUrl: 'https://api.synthetic.invalid',
          transport: MockClient((r) async {
            final k = '${r.method} ${r.url.path}';
            calls.add(k);
            dynamic data;
            if (k == 'GET /api/v1/classrooms/c/tests') {
              data = {
                'role': 'student',
                'tests': [
                  {
                    'id': 't',
                    'title': 'Synthetic text test',
                    'availability': 'active',
                    'durationMinutes': 20,
                    'totalMarks': 1,
                    'canStart': true,
                    'attemptLimit': 1,
                    'attemptsUsed': 0,
                    'proctored': false,
                    'requirements': {
                      'camera': false,
                      'identity': false,
                      'fullscreen': false,
                    },
                  },
                ],
              };
            } else if (k == 'POST /api/v1/tests/t/attempts' ||
                k == 'GET /api/v1/attempts/a') {
              data = attempt();
            } else if (k == 'PUT /api/v1/attempts/a/answers/q') {
              if (saveFails) {
                return http.Response(
                  jsonEncode({'saved': false, 'stale': true, 'revision': 9}),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }
              final p = obj(jsonDecode(r.body));
              saved['q'] = {
                'response': p['response'],
                'markedForReview': false,
                'revision': p['revision'],
              };
              data = {'saved': true, 'revision': p['revision']};
            } else if (k == 'POST /api/v1/attempts/a/submit') {
              data = {
                'attemptId': 'a',
                'status': 'submitted',
                'submittedAt': DateTime.now().toUtc().toIso8601String(),
              };
            } else {
              throw StateError('Unexpected: $k');
            }
            return http.Response(
              jsonEncode(data),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: AssessmentScreen(
              api: api,
              classroomId: 'c',
              isTeacher: false,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Start'));
        await tester.pumpAndSettle();
        expect(find.text('Start timed attempt?'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(calls.contains('POST /api/v1/tests/t/attempts'), isFalse);
        await tester.tap(find.widgetWithText(FilledButton, 'Start attempt'));
        await tester.pumpAndSettle();
        expect(find.text('Write a color'), findsOneWidget);
        await tester.enterText(find.byType(TextFormField), 'blue');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Submit exam'));
        await tester.tap(find.text('Submit exam'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Submit'));
        await tester.pumpAndSettle();
        if (saveFails) {
          expect(calls.contains('POST /api/v1/attempts/a/submit'), isFalse);
          expect(find.text('Submission confirmed'), findsNothing);
          expect(find.textContaining('Not saved'), findsWidgets);
          await tester.pumpWidget(const SizedBox());
          api.dispose();
          return;
        }
        expect(find.text('Submission confirmed'), findsOneWidget);
        expect(saved['q']['response'], {'text': 'blue'});
        expect(
          calls.indexOf('GET /api/v1/attempts/a'),
          lessThan(calls.indexOf('POST /api/v1/attempts/a/submit')),
        );
        await tester.pumpWidget(const SizedBox());
        api.dispose();
      },
    );
  }
}
