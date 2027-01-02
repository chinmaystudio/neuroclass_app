import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuroclassmobile/features/home/release_notes.dart';

void main() {
  testWidgets('release notes are scrollable, versioned and dismissible', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () => showMobileReleaseNotes(context),
                child: const Text("What's new"),
              );
            },
          ),
        ),
      ),
    );
    await t.tap(find.text("What's new"));
    await t.pumpAndSettle();
    expect(find.text("What's new in NeuroClass 2.0.5"), findsOneWidget);
    expect(find.text('More reliable assessments'), findsOneWidget);
    expect(
      find.text('Windows desktop is not part of this update.'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
