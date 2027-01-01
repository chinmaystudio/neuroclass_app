import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroclassmobile/features/home/classroom_invite.dart';
import 'package:neuroclassmobile/features/home/ai_connector_screen.dart';
import 'package:neuroclassmobile/features/home/home_source.dart';
import 'package:neuroclassmobile/features/home/home_widgets.dart';

void main() {
  const first = NeuroClassroom(id: 'class1', name: 'Class One', code: 'ABC123');
  const second = NeuroClassroom(
    id: 'class2',
    name: 'Class Two',
    code: 'XYZ789',
  );
  test('invitation links isolate classrooms and reject injection', () {
    expect(
      classroomInviteUri(first.code).toString(),
      'https://neuroclass.pages.dev/student/invite#join=ABC123',
    );
    expect(
      classroomInviteUri(second.code).toString(),
      'https://neuroclass.pages.dev/student/invite#join=XYZ789',
    );
    expect(classroomInviteUri('abc123'), classroomInviteUri('ABC123'));
    for (final invalid in [
      '',
      '12345',
      'ABC123&token=secret',
      'https://example.com',
      'ABC12_',
    ]) {
      expect(classroomInviteUri(invalid), isNull);
    }
  });
  test('native connector prompts preserve consent and role scope', () {
    final teacher = neuroConnectorPrompt(
      'Claude',
      ConnectorAccess.records,
      teacher: true,
    );
    expect(teacher, contains(neuroMcpServer));
    expect(teacher, contains('neuroclass-claude'));
    expect(
      teacher,
      contains(
        'classrooms:read assessments:read teacher:manage teacher:records',
      ),
    );
    expect(teacher, contains('without calling them'));
    final student = neuroConnectorPrompt(
      'ChatGPT',
      ConnectorAccess.records,
      teacher: false,
    );
    expect(student, contains('neuroclass-chatgpt'));
    expect(student, isNot(contains('teacher:')));
    expect(student, contains('Let me approve access'));
  });
  testWidgets('each teacher card shares its own link, student actions absent', (
    t,
  ) async {
    final sent = <String>[];
    const channel = MethodChannel('neuroclass/classroom_share');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'share');
      sent.add(call.arguments as String);
      return true;
    });
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ClassTile(first, onTap: () {}, isTeacher: true),
              ClassTile(second, onTap: () {}, isTeacher: true),
              ClassTile(first, onTap: () {}),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Share'), findsNWidgets(2));
    expect(find.text('Copy code'), findsNWidgets(2));
    await t.tap(find.text('Share').first);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Share').last);
    await t.tap(find.text('Share').last);
    await t.pumpAndSettle();
    expect(sent, [
      classroomInviteUri(first.code).toString(),
      classroomInviteUri(second.code).toString(),
    ]);
  });
  testWidgets(
    'student integrations are read-only and never request teacher grants',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: AiConnectorScreen(teacher: false)),
      );
      expect(find.text('Read-only (student account)'), findsOneWidget);
      expect(find.byType(DropdownButton<ConnectorAccess>), findsNothing);
    },
  );
  testWidgets('fallback shows link when platform share unavailable', (t) async {
    const channel = MethodChannel('neuroclass/classroom_share');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => false,
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ClassroomInviteActions(code: 'ABC123')),
      ),
    );
    await t.tap(find.text('Share'));
    await t.pumpAndSettle();
    expect(
      find.text('https://neuroclass.pages.dev/student/invite#join=ABC123'),
      findsOneWidget,
    );
  });
}
