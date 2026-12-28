import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neuroclassmobile/core/auth_controller.dart';
import 'package:neuroclassmobile/core/neuro_api.dart';
import 'package:neuroclassmobile/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_controller_test.dart' show FakeAuth, fakeUser;

void main() {
  testWidgets(
    'root modal is preserved on same-account refresh but removed on verified role loss or account switch',
    (tester) async {
      final source = FakeAuth()
        ..user = fakeUser('fixture-a')
        ..row = {'role': 'student', 'role_chosen_at': 'confirmed'};
      final auth = AuthController.withGateway(source);
      final transport = MockClient((_) async => http.Response('[]', 200));
      final sdk = SupabaseClient(
        'https://synthetic.invalid',
        'fixture-public',
        httpClient: transport,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final api = NeuroApi.withAccess(
        sdk,
        session: (_) async => (userId: 'fixture-a', token: 'fixture'),
        transport: transport,
        baseUrl: 'https://api.synthetic.invalid',
      );
      addTearDown(() {
        auth.dispose();
        api.dispose();
        sdk.dispose();
      });
      await auth.initialize();
      await tester.pumpWidget(NeuroClassApp(api: api, auth: auth));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      NavigatorState root() =>
          tester.state<NavigatorState>(find.byType(Navigator).first);
      root().push<void>(
        DialogRoute<void>(
          context: root().context,
          builder: (_) =>
              const AlertDialog(content: Text('fixture private exam dialog')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('fixture private exam dialog'), findsOneWidget);

      await auth.refresh();
      await tester.pump();
      expect(find.text('fixture private exam dialog'), findsOneWidget);

      source.fail = true;
      await auth.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('fixture private exam dialog'), findsNothing);
      expect(
        find.text('Your classroom role could not be loaded'),
        findsOneWidget,
      );

      source.fail = false;
      await auth.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      root().push<void>(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('fixture private route')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('fixture private route'), findsOneWidget);
      source.user = fakeUser('fixture-b');
      await auth.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('fixture private route'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
}
