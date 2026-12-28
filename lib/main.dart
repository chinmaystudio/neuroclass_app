import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/auth_controller.dart';
import 'core/neuro_api.dart';
import 'core/mobile_oauth.dart';
import 'features/home/home_screen.dart';
import 'screens/auth_screen.dart';
import 'theme/neuro_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await neuroAppearance.initialize();
  runApp(const NeuroClassBootstrap());
}

/// The app never holds a database administrator key. The shared production
/// account gets its own RLS-limited session using the public project key.
class NeuroClassBootstrap extends StatefulWidget {
  const NeuroClassBootstrap({super.key});
  @override
  State<NeuroClassBootstrap> createState() => _NeuroClassBootstrapState();
}

class _NeuroClassBootstrapState extends State<NeuroClassBootstrap> {
  late Future<({NeuroApi api, AuthController auth})> initial;
  NeuroApi? _api;
  AuthController? _auth;
  MobileOAuthFlow? _oauth;
  StreamSubscription<Uri>? _oauthLinks;

  @override
  void initState() {
    super.initState();
    initial = _initialize();
  }

  Future<({NeuroApi api, AuthController auth})> _initialize() async {
    final callback = neuroGoogleRedirectUrl == 'neuroclass://auth/callback'
        ? neuroGoogleRedirectUrl
        : '';
    final pkceStorage = NeuroSecurePkceStorage(
      Uri.parse(neuroSupabaseUrl).host,
    );
    await Supabase.initialize(
      url: neuroSupabaseUrl,
      publishableKey: neuroSupabasePublishableKey,
      authOptions: FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        localStorage: NeuroSecureSessionStorage(
          Uri.parse(neuroSupabaseUrl).host,
        ),
        pkceAsyncStorage: pkceStorage,
        // Handle links only through our pending PKCE flow, not globally.
        detectSessionInUri: false,
      ),
    );
    final client = Supabase.instance.client;
    final api = NeuroApi(client);
    final oauth = callback.isEmpty
        ? null
        : MobileOAuthFlow(
            storage: pkceStorage,
            hasSession: () => client.auth.currentSession != null,
            exchange: (code) async {
              await client.auth.exchangeCodeForSession(code);
            },
            // Pinned GoTrue 2.27.4 PKCE storage key. Delete only the verifier,
            // never the signed-in session or other protected storage.
            clearVerifier: () => pkceStorage.removeItem(
              key: 'supabase.auth.token-code-verifier',
            ),
          );
    await oauth?.restore();
    final auth = AuthController(
      client,
      googleRedirectUrl: callback,
      oauthFlow: oauth,
    );
    _api = api;
    _auth = auth;
    _oauth = oauth;
    unawaited(auth.initialize());
    if (oauth != null) {
      final links = AppLinks();
      _oauthLinks = links.uriLinkStream.listen(
        (link) => unawaited(oauth.handle(link)),
        onError: (Object _) => oauth.linkError(),
      );
      unawaited(() async {
        try {
          final link = await links.getInitialLink();
          if (mounted && link != null) await oauth.handle(link);
        } catch (_) {
          oauth.linkError();
        }
      }());
    }
    return (api: api, auth: auth);
  }

  @override
  void dispose() {
    _oauthLinks?.cancel();
    _auth?.dispose();
    _oauth?.dispose();
    _api?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: initial,
    builder: (context, snapshot) {
      final state = snapshot.data;
      if (state != null) return NeuroClassApp(api: state.api, auth: state.auth);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'NeuroClass',
        theme: neuroTheme(Brightness.light),
        darkTheme: neuroTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: snapshot.hasError
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.info_outline, size: 36),
                        const SizedBox(height: 16),
                        Text(
                          'NeuroClass could not initialize.',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Check your connection and restart the app. No classroom changes were made.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    )
                  : const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 20),
                        Text('Starting NeuroClass'),
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );
}

class NeuroClassApp extends StatelessWidget {
  final NeuroApi api;
  final AuthController auth;
  const NeuroClassApp({super.key, required this.api, required this.auth});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: neuroAppearance,
    builder: (context, mode, _) => ListenableBuilder(
      listenable: auth,
      builder: (context, _) => MaterialApp(
        // The root navigator is part of the authorization boundary too: modal
        // dialogs, sheets and explicitly root-pushed pages must not survive a
        // revoked role, sign-out, or account switch. Same-account token/role
        // refresh retains the key, preserving an in-progress exam.
        key: ValueKey((auth.phase, auth.user?.id, auth.role)),
        debugShowCheckedModeBanner: false,
        title: 'NeuroClass',
        theme: neuroTheme(Brightness.light),
        darkTheme: neuroTheme(Brightness.dark),
        themeMode: mode,
        home: ListenableBuilder(
          listenable: auth,
          builder: (context, _) {
            switch (auth.phase) {
              case AuthPhase.loading:
                return const Scaffold(
                  body: Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: 'Loading your account',
                    ),
                  ),
                );
              case AuthPhase.signedOut:
                return AuthScreen(auth: auth);
              case AuthPhase.needsRole:
                return ChooseRoleScreen(auth: auth);
              case AuthPhase.signedIn:
                return HomeScreen(
                  key: ValueKey((auth.user?.id, auth.role)),
                  api: api,
                  auth: auth,
                );
              case AuthPhase.error:
                return AuthRecoveryScreen(auth: auth);
            }
          },
        ),
      ),
    ),
  );
}
