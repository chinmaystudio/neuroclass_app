import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/features/learning/learning_api.dart';
import 'package:neuroclassmobile/features/learning/tutor_screen.dart';

class CaptureApi implements NeuroApi {
  String? path, method, fileName, mime;
  Map<String, String>? fields;
  Object? body;
  @override
  Future<dynamic> post(String path, {Object? body}) async {
    this.path = path;
    this.body = body;
    method = 'POST';
    if (path == '/api/v1/code/run') {
      return {
        'run': {'status': 'ok', 'stdout': 'synthetic'},
      };
    }
    if (path.endsWith('/classroom-answer')) {
      return {
        'success': true,
        'threadId': 'threadA',
        'assistantMessageId': 'msg2',
        'answer': {
          'answer': 'A vector has magnitude and direction.',
          'citations': [
            {'source': 'Lesson 2.pdf'},
          ],
          'confidence': 'high',
        },
      };
    }
    return {'id': 'assignmentX'};
  }

  @override
  Future<dynamic> patch(String path, {Object? body}) async {
    this.path = path;
    this.body = body;
    method = 'PATCH';
    return {'id': 'assignmentX'};
  }

  @override
  Future<dynamic> multipart(
    String path, {
    Map<String, String> fields = const {},
    List<http.MultipartFile> files = const [],
    List<int>? bytes,
    String? filename,
    String? mimeType,
    String fileField = 'file',
    String method = 'POST',
  }) async {
    this.path = path;
    this.fields = fields;
    fileName = filename;
    mime = mimeType;
    this.method = method;
    body = bytes;
    return {
      'material': {'id': 'materialX', 'extraction_status': 'pending'},
      'message': 'Queued for extraction.',
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FixtureTutor extends LearningApi {
  FixtureTutor(super.api, super.classroomId);
  @override
  Future<List<Json>> threads() async => [
    {'id': 'threadA', 'title': 'Vectors', 'created_at': '2026-12-28T03:00:00Z'},
  ];
  @override
  Future<List<Json>> messages(String tid) async => [
    {'id': 'msg1', 'role': 'user', 'content': 'What about vectors?'},
  ];
}

void main() {
  test('a mislabeled PDF is rejected before sending any request', () async {
    final api = CaptureApi();
    final s = LearningApi(api, 'class-a');
    await expectLater(
      s.uploadMaterial(
        LocalUpload(
          'lesson.pdf',
          'application/pdf',
          Uint8List.fromList([1, 2, 3]),
        ),
      ),
      throwsFormatException,
    );
    expect(api.path, isNull);
    expect(api.body, isNull);
  });

  test('native upload carries classroom scope, bytes and declared file type, not a local path', () async {
    final api = CaptureApi();
    final s = LearningApi(api, 'class-a');
    final pdf =
        '%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n'.codeUnits;
    final r = await s.uploadMaterial(
      LocalUpload('lesson.pdf', 'application/pdf', Uint8List.fromList(pdf)),
    );
    expect(api.path, '/api/materials');
    expect(api.fields, {'classroomId': 'class-a'});
    expect(api.mime, 'application/pdf');
    expect(api.fileName, 'lesson.pdf');
    expect(api.body, pdf);
    expect(r['material']['extraction_status'], 'pending');
  });
  test('teacher create/edit, publish and human grade use versioned API; sandbox run is separate', () async {
    final api = CaptureApi(), s = LearningApi(api, 'class-a');
    await s.create({'title': 'Practice'});
    expect(api.path, '/api/v1/classrooms/class-a/assignments');
    await s.edit('assignmentX', {'title': 'Updated'});
    expect(api.method, 'PATCH');
    expect(api.path, '/api/v1/assignments/assignmentX');
    await s.status('assignmentX', 'publish');
    expect(api.path, '/api/v1/assignments/assignmentX/publish');
    await s.grade('s1', 7.5, 'Explain step two.', false);
    expect(api.path, '/api/v1/submissions/s1/grade');
    expect(api.body, {
      'score': 7.5,
      'feedback': 'Explain step two.',
      'returnToStudent': false,
    });
    await s.runCode(
      'assignmentX',
      'python',
      'print(input())',
      samples: false,
      stdin: 'hello',
    );
    expect(api.path, '/api/v1/code/run');
    expect(api.body, {
      'contextType': 'assignment',
      'contextId': 'assignmentX',
      'language': 'python',
      'source': 'print(input())',
      'mode': 'custom',
      'stdin': 'hello',
    });
  });
  testWidgets(
    'tutor loads scoped history, keeps thread continuity and renders returned source',
    (t) async {
      final api = CaptureApi(), s = FixtureTutor(api, 'class-a');
      await t.pumpWidget(MaterialApp(home: TutorScreen(service: s)));
      await t.pumpAndSettle();
      expect(find.text('What about vectors?'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Give an example');
      await t.tap(find.byTooltip('Send question'));
      await t.pumpAndSettle();
      expect(api.body, {
        'classroomId': 'class-a',
        'question': 'Give an example',
        'threadId': 'threadA',
      });
      expect(
        find.text('A vector has magnitude and direction.'),
        findsOneWidget,
      );
      expect(find.text('Sources: Lesson 2.pdf'), findsOneWidget);
    },
  );
}
