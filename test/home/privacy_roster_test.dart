import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuroclassmobile/features/home/privacy_settings.dart';
import 'package:neuroclassmobile/features/home/roster_screen.dart';
import 'package:neuroclassmobile/theme/neuro_theme.dart';

import 'home_test.dart' show FakeHome, sample;

class FakeRoster implements RosterReader {
  int detailCalls = 0;
  final terms = <String>[];
  @override
  Future<List<RosterEntry>> readPage(
    String id,
    int offset,
    int size, {
    required String by,
    required String term,
  }) async {
    terms.add('$by:$term');
    final all = List.generate(
      51,
      (i) => RosterEntry(
        '$i',
        'Student $i',
        'R$i',
        i == 0 ? 'REGISTERED' : 'NOT_REGISTERED',
      ),
    );
    return all
        .where(
          (r) => (by == 'roll' ? r.roll : r.name).toLowerCase().contains(
            term.toLowerCase(),
          ),
        )
        .skip(offset)
        .take(size + 1)
        .toList();
  }

  @override
  Future<RosterEntry> readDetail(String id, String studentId) async {
    detailCalls++;
    return RosterEntry(
      studentId,
      'Student $studentId',
      'R$studentId',
      'REGISTERED',
      email: 'sample@example.invalid',
    );
  }
}

void main() {
  testWidgets(
    'student biometric clear requires case-sensitive confirmation and cancellation is inert',
    (t) async {
      final f = FakeHome();
      await t.pumpWidget(
        MaterialApp(
          theme: neuroTheme(Brightness.light),
          home: Scaffold(
            body: StudentBiometricSettings(source: f, chooseClass: () {}),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Delete app Face ID data'));
      await t.pumpAndSettle();
      expect(f.clears, 0);
      final action = find.widgetWithText(FilledButton, 'Delete Face ID data');
      await t.enterText(
        find.widgetWithText(TextField, 'Confirmation text'),
        'delete',
      );
      await t.pump();
      expect(t.widget<FilledButton>(action).onPressed, isNull);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(f.clears, 0);
      await t.tap(find.text('Delete app Face ID data'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Confirmation text'),
        'DELETE',
      );
      await t.pump();
      await t.tap(action);
      await t.pumpAndSettle();
      expect(f.clears, 1);
      expect(
        find.textContaining('No classroom currently marks'),
        findsOneWidget,
      );
      expect(
        find.textContaining('1 enrollment record updated'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'teacher classroom deletion is not run until exact name and final tap',
    (t) async {
      final f = FakeHome()..rooms = [sample];
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  c,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: ClassroomDeleteAction(room: sample, source: f),
                    ),
                  ),
                ),
                child: const Text('Open owner settings'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open owner settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Classroom management'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete classroom'));
      await t.pumpAndSettle();
      final action = find.widgetWithText(FilledButton, 'Permanently delete');
      expect(t.widget<FilledButton>(action).onPressed, isNull);
      await t.enterText(find.byType(TextField), 'Other class');
      await t.pump();
      expect(t.widget<FilledButton>(action).onPressed, isNull);
      await t.enterText(find.byType(TextField), sample.name);
      await t.pump();
      expect(f.deletes, 0);
      await t.tap(action);
      await t.pumpAndSettle();
      expect(f.deletes, 1);
      expect(find.text('Open owner settings'), findsOneWidget);
    },
  );
  testWidgets('roster query and contact read are scoped to selected rows', (
    t,
  ) async {
    final reader = FakeRoster();
    await t.pumpWidget(
      MaterialApp(
        home: RosterScreen.withReader(reader: reader, room: sample),
      ),
    );
    await t.pumpAndSettle();
    expect(reader.detailCalls, 0);
    expect(find.text('Student 0'), findsOneWidget);
    expect(find.textContaining('sample@example.invalid'), findsNothing);
    await t.tap(find.text('Roll number'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'R50');
    await t.pump(const Duration(milliseconds: 360));
    await t.pumpAndSettle();
    expect(reader.terms.last, 'roll:R50');
    await t.tap(find.text('Student 50'));
    await t.pumpAndSettle();
    expect(reader.detailCalls, 1);
    expect(find.textContaining('sample@example.invalid'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.textContaining('sample@example.invalid'), findsNothing);
  });
}
