import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/features/learning/assignment_detail.dart';
import 'package:neuroclassmobile/features/learning/draft_journal.dart';
import 'package:neuroclassmobile/features/learning/learning_api.dart';

import 'draft_journal_test.dart' show DeferredVault;
import 'learning_test.dart' show FakeApi;

class ScopedApi extends FakeApi {
  ScopedApi(this.uid);
  final String uid;
  @override
  String get workspaceUserId => uid;
}

String journalKey(String uid) => 'nc:assignment-draft:v1:$uid:class1:a1';

Widget page(ScopedApi api, DraftStore store) => AssignmentDetail(
  key: ValueKey(api.uid),
  service: LearningApi(api, 'class1'),
  id: 'a1',
  isTeacher: false,
  draftStore: store,
);

void main() {
  testWidgets(
    'forced account switch during delayed encrypted write retains latest edit only for original account',
    (t) async {
      final vault = DeferredVault();
      final oldAccount = ScopedApi('fixture-a');
      final newAccount = ScopedApi('fixture-b');
      await t.pumpWidget(MaterialApp(home: page(oldAccount, vault)));
      await t.pumpAndSettle();
      final gate = Completer<void>();
      vault.writeGate = gate;
      final editor = find.byType(TextField).first;
      await t.enterText(editor, 'first fixture edit');
      await t.pump();
      expect(vault.writes, 1);
      await t.enterText(editor, 'last fixture edit');
      await t.pump();

      // Auth scope replacement can occur before platform storage settles.
      await t.pumpWidget(MaterialApp(home: page(newAccount, vault)));
      await t.pump();
      expect(find.text('last fixture edit'), findsNothing);
      expect(find.text('Unsent edits on this device'), findsNothing);
      gate.complete();
      await t.pump();
      await t.pump();
      final oldJournal = DraftJournal(
        journalKey(oldAccount.uid),
        storage: vault,
      );
      final newJournal = DraftJournal(
        journalKey(newAccount.uid),
        storage: vault,
      );
      expect(await oldJournal.read(), {'textResponse': 'last fixture edit'});
      expect(await newJournal.read(), isNull);
      expect(oldAccount.patches, isEmpty);

      await t.pumpWidget(MaterialApp(home: page(oldAccount, vault)));
      await t.pumpAndSettle();
      expect(find.text('Unsent edits on this device'), findsOneWidget);
      expect(find.text('last fixture edit'), findsNothing);
      await t.ensureVisible(find.text('View unsent copy'));
      await t.tap(find.text('View unsent copy'));
      await t.pumpAndSettle();
      expect(find.text('last fixture edit'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit back discard deletes only own queued journal and does not recreate it on disposal',
    (t) async {
      final vault = DeferredVault();
      final api = ScopedApi('fixture-a');
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => page(api, vault)),
                ),
                child: const Text('Open assignment'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open assignment'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'discard fixture');
      await t.pump();
      final journal = DraftJournal(journalKey(api.uid), storage: vault);
      expect(await journal.read(), {'textResponse': 'discard fixture'});
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Unsaved draft'), findsOneWidget);
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
      expect(find.text('Open assignment'), findsOneWidget);
      expect(await journal.read(), isNull);
      expect(api.patches, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'storage outage is visible, later edit retries, forced role-loss persists recovery',
    (t) async {
      final vault = DeferredVault();
      final api = ScopedApi('fixture-role');
      await t.pumpWidget(MaterialApp(home: page(api, vault)));
      await t.pumpAndSettle();
      vault.failNextWrite = true;
      await t.enterText(find.byType(TextField).first, 'failed fixture');
      await t.pump();
      final warning = find.textContaining(
        'Encrypted device recovery is unavailable',
      );
      expect(warning, findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'retry fixture');
      await t.pump();
      expect(warning, findsNothing);

      // A role/profile failure removes the authorized editor, not its recovery.
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Role unavailable'))),
      );
      await t.pump();
      final journal = DraftJournal(journalKey(api.uid), storage: vault);
      expect(await journal.read(), {'textResponse': 'retry fixture'});
      expect(t.takeException(), isNull);
    },
  );
}
