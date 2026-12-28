import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/core/auth_controller.dart';
import 'package:neuroclassmobile/screens/auth_screen.dart';
import 'package:neuroclassmobile/theme/neuro_theme.dart';

import 'core/auth_controller_test.dart' show FakeAuth;

void main() {
  testWidgets('phone registration is scrollable and consent is required', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final source = FakeAuth();
    final auth = AuthController.withGateway(source);
    addTearDown(auth.dispose);
    await auth.initialize();
    await tester.pumpWidget(
      MaterialApp(
        theme: neuroTheme(Brightness.light),
        home: ListenableBuilder(
          listenable: auth,
          builder: (context, child) => AuthScreen(auth: auth),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in to NeuroClass'), findsOneWidget);
    final create = find.text('New to NeuroClass? Create an account');
    await tester.ensureVisible(create);
    await tester.tap(create);
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Create account');
    await tester.ensureVisible(submit);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final consent = find.byType(CheckboxListTile);
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    expect(source.signupCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'dark mobile login has a visible fallback when Google callback is absent',
    (tester) async {
      final auth = AuthController.withGateway(FakeAuth());
      addTearDown(auth.dispose);
      await auth.initialize();
      await tester.pumpWidget(
        MaterialApp(
          theme: neuroTheme(Brightness.dark),
          home: AuthScreen(auth: auth),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Google sign-in is not yet configured for the mobile app. Use email and password.',
        ),
        findsOneWidget,
      );
      expect(find.text('Continue with Google'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
