import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/features/learning/learning_api.dart';
import 'package:neuroclassmobile/features/learning/draft_queue.dart';
import 'package:neuroclassmobile/features/learning/materials_screen.dart';
import 'package:neuroclassmobile/features/learning/assignment_detail.dart';
import 'package:neuroclassmobile/features/learning/assignments_screen.dart';

class FakeApi implements NeuroApi {
  @override
  String? get workspaceUserId => null;
  final calls = <String>[];
  final patches = <Object?>[];
  bool rejectSave = false, maskReceipt = false;
  dynamic lastDraft;
  String submissionStatus = 'draft';
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    calls.add('GET $path');
    if (path == '/api/materials') {
      expect(query, {'classroomId': 'class1'});
      return {
        'materials': [
          {
            'id': 'doc1',
            'name': 'Vectors.pdf',
            'extraction_status': 'ready',
            'size_bytes': 6080,
          },
        ],
      };
    }
    if (path.endsWith('/assignments')) {
      return {
        'assignments': [brief],
      };
    }
    if (path.endsWith('/my-submission')) {
      return {
        'submission': lastDraft == null
            ? null
            : {
                'id': 's1',
                'status': submissionStatus,
                'textResponse': (lastDraft as Map)['textResponse'],
                'files': [],
              },
      };
    }
    return brief;
  }

  Json get brief => {
    'id': 'a1',
    'title': 'Explain vectors',
    'status': 'published',
    'totalMarks': 10,
    'assignmentType': 'text',
    'instructions': 'Explain one example.',
    'allowResubmission': true,
    'attachments': [],
  };
  @override
  Future<dynamic> put(String path, {Object? body}) async {
    calls.add('PUT $path');
    patches.add(body);
    if (rejectSave) {
      throw const ApiException(503, 'Save did not reach the server.');
    }
    lastDraft = body;
    return {'savedAt': '2026-12-28T00:00:00Z'};
  }

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    calls.add('POST $path');
    if (path.endsWith('/submit')) {
      submissionStatus = 'submitted';
      return {
        'submission': {
          'id': 's1',
          'status': maskReceipt ? 'draft' : 'submitted',
          'submittedAt': '2026-12-28T00:00:00Z',
          'files': [],
        },
      };
    }
    if (path.endsWith('/classroom-answer')) {
      return {
        'success': true,
        'threadId': 't1',
        'answer': {
          'answer': 'Vectors have a magnitude and direction.',
          'citations': [
            {'source': 'Vectors.pdf'},
          ],
        },
      };
    }
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('reset while an old write is in flight cannot acknowledge the new editor generation', () async {
    final queue = DraftQueue();
    final gate = Completer<void>();
    queue.changed();
    final old = queue.flush({'text': 'old'}, (_) => gate.future);
    await Future<void>.delayed(Duration.zero);
    queue.reset();
    queue.changed();
    gate.complete();
    await old;
    expect(queue.dirty, isTrue);
    await queue.flush({'text': 'new'}, (_) async {});
    expect(queue.dirty, isFalse);
  });

  test(
    'a failed or older acknowledgement cannot erase a newer assignment edit',
    () async {
      final q = DraftQueue();
      final gate = Completer<void>();
      final sent = <String>[];
      q.changed();
      final a = q.flush({'text': 'first'}, (body) async {
        sent.add(body['text']);
        await gate.future;
      });
      q.changed();
      final b = q.flush({'text': 'second'}, (body) async {
        sent.add(body['text']);
        throw const FormatException('offline');
      });
      gate.complete();
      await a;
      await expectLater(b, throwsFormatException);
      expect(q.dirty, true);
      expect(sent, ['first', 'second']);
      await q.flush({'text': ''}, (body) async {
        expect(body['text'], '');
      });
      expect(q.dirty, false);
    },
  );
  test('service validates the submission state and keeps class-grounded chat on the server', () async {
    final fake = FakeApi()..maskReceipt = true;
    final svc = LearningApi(fake, 'class1');
    await expectLater(svc.submit('a1'), throwsFormatException);
    final result = await svc.ask('Explain vectors', 't1');
    expect(citationsOf(result['answer']['citations']), ['Vectors.pdf']);
    expect(fake.calls, contains('POST /api/ai/classroom-answer'));
  });
  testWidgets(
    'student sees materials and tutor, not the teacher upload action',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: MaterialsScreen(
            api: FakeApi(),
            classroomId: 'class1',
            isTeacher: false,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Vectors.pdf'), findsOneWidget);
      expect(find.text('Tutor ready'), findsOneWidget);
      expect(find.text('Ask the classroom tutor'), findsOneWidget);
      expect(find.text('Upload material'), findsNothing);
    },
  );
  testWidgets('teacher sees classroom assignment authoring controls', (
    t,
  ) async {
    final api = FakeApi();
    await t.pumpWidget(
      MaterialApp(
        home: AssignmentsScreen(
          api: api,
          classroomId: 'class1',
          isTeacher: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Create assignment'), findsOneWidget);
    expect(find.text('Explain vectors'), findsOneWidget);
    expect(api.calls, contains('GET /api/v1/classrooms/class1/assignments'));
  });
  testWidgets(
    'manual submit stops on failed draft acknowledgement; successful retry confirms submitted',
    (t) async {
      final fake = FakeApi()..rejectSave = true;
      await t.pumpWidget(
        MaterialApp(
          home: AssignmentDetail(
            service: LearningApi(fake, 'class1'),
            id: 'a1',
            isTeacher: false,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextField).first,
        'A vector has direction.',
      );
      Future<void> submit() async {
        final open = find.text('Submit assignment');
        await t.scrollUntilVisible(
          open,
          140,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 30,
        );
        await t.ensureVisible(open);
        await t.pump();
        await t.tap(open);
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        await t.tap(find.widgetWithText(FilledButton, 'Submit'));
        await t.pumpAndSettle();
      }

      await submit();
      expect(fake.calls.where((x) => x.endsWith('/submit')), isEmpty);
      expect(find.text('A vector has direction.'), findsOneWidget);
      fake.rejectSave = false;
      await submit();
      expect(fake.calls.where((x) => x.endsWith('/submit')).length, 1);
      expect(
        find.text('The server confirmed your submission.'),
        findsOneWidget,
      );
    },
  );
}
