import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'neuro_api.dart';
import 'mobile_oauth.dart';

export 'mobile_oauth.dart' show matchesNeuroOAuthCallback;

/// Use with FlutterAuthClientOptions(localStorage: ...). Only the Supabase SDK
/// receives these persisted bytes. No user role or password is cached here.
class NeuroSecureSessionStorage extends LocalStorage {
  NeuroSecureSessionStorage(String projectHost, {FlutterSecureStorage? storage})
    : _key = 'neuroclass.auth.$projectHost',
      _store = storage ?? const FlutterSecureStorage();
  final String _key;
  final FlutterSecureStorage _store;
  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() => _store.read(key: _key);
  @override
  Future<bool> hasAccessToken() => _store.containsKey(key: _key);
  @override
  Future<void> persistSession(String persistSessionString) =>
      _store.write(key: _key, value: persistSessionString);
  @override
  Future<void> removePersistedSession() => _store.delete(key: _key);
}

class NeuroSecurePkceStorage extends GotrueAsyncStorage {
  NeuroSecurePkceStorage(String projectHost, {FlutterSecureStorage? storage})
    : _prefix = 'neuroclass.pkce.$projectHost.',
      _store = storage ?? const FlutterSecureStorage();
  final String _prefix;
  final FlutterSecureStorage _store;
  @override
  Future<String?> getItem({required String key}) =>
      _store.read(key: _prefix + key);
  @override
  Future<void> setItem({required String key, required String value}) =>
      _store.write(key: _prefix + key, value: value);
  @override
  Future<void> removeItem({required String key}) =>
      _store.delete(key: _prefix + key);
}

enum AuthPhase { loading, signedOut, needsRole, signedIn, error }

class AuthActionException implements Exception {
  const AuthActionException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Test seam for sign-in and profile reads. UI must always use AuthController;
/// only the RPC/database selects the effective role.
abstract interface class NeuroAuthGateway {
  User? get user;
  Stream<User?> get changes;
  Future<Map<String, dynamic>?> profile(String uid);
  Future<void> login(String email, String password);
  Future<bool> signup(String email, String password, String role, String name);
  Future<void> selectRole(String role);
  Future<void> google(String redirect);
  Future<void> logout();
  void dispose();
}

class _SupabaseGateway implements NeuroAuthGateway {
  _SupabaseGateway(this.client) : _publicHttp = http.Client();
  final SupabaseClient client;
  final http.Client _publicHttp;
  @override
  User? get user => client.auth.currentUser;
  @override
  Stream<User?> get changes =>
      client.auth.onAuthStateChange.map((e) => e.session?.user);
  @override
  Future<Map<String, dynamic>?> profile(String uid) async {
    try {
      return await client
          .from('users')
          .select('role,role_chosen_at')
          .eq('uid', uid)
          .maybeSingle();
    } on PostgrestException catch (e) {
      final who = client.auth.currentUser;
      if (e.code != '42703' ||
          who?.id != uid ||
          who?.appMetadata['provider'] != 'email') {
        rethrow;
      }
      final row = await client
          .from('users')
          .select('role')
          .eq('uid', uid)
          .maybeSingle();
      return row == null
          ? null
          : {'role': row['role'], 'role_chosen_at': 'legacy-email-profile'};
    }
  }

  @override
  Future<void> login(String email, String password) async {
    await client.auth.signInWithPassword(email: email, password: password);
  }

  @override
  Future<bool> signup(
    String email,
    String password,
    String role,
    String name,
  ) async {
    final result = await client.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': name, 'role': role},
    );
    return result.session ==
        null; // Confirmation required; never manufacture a session.
  }

  @override
  Future<void> selectRole(String role) async {
    final confirmed = await client.rpc(
      'nc_choose_role',
      params: {'p_role': role},
    );
    if (confirmed != 'teacher' && confirmed != 'student') {
      throw const AuthActionException(
        'NeuroClass could not confirm a classroom role.',
      );
    }
  }

  @override
  Future<void> google(String redirect) async {
    // This call sends only the public app key, not a user's session or account.
    final req =
        http.Request('GET', Uri.parse('$neuroSupabaseUrl/auth/v1/settings'))
          ..followRedirects = false
          ..headers['apikey'] = neuroSupabasePublishableKey;
    final res = await _publicHttp
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      throw const AuthActionException(
        'Could not check Google sign-in availability. Use email or try again.',
      );
    }
    final data = jsonDecode(res.body);
    if (data is! Map ||
        data['external'] is! Map ||
        data['external']['google'] != true) {
      throw const AuthActionException(
        'Google sign-in is not enabled for this NeuroClass project. Use email and password.',
      );
    }
    final opened = await client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: redirect,
      authScreenLaunchMode: LaunchMode.externalApplication,
      queryParams: {'prompt': 'select_account'},
    );
    if (!opened) {
      throw const AuthActionException('Could not open the sign-in browser.');
    }
  }

  @override
  Future<void> logout() => client.auth.signOut(scope: SignOutScope.local);
  @override
  void dispose() {
    _publicHttp.close();
  }
}

const neuroGoogleRedirectUrl = String.fromEnvironment(
  'NEUROCLASS_GOOGLE_REDIRECT_URL',
);

class AuthController extends ChangeNotifier {
  AuthController(
    SupabaseClient client, {
    String? googleRedirectUrl,
    MobileOAuthFlow? oauthFlow,
  }) : _source = _SupabaseGateway(client),
       _redirect = googleRedirectUrl ?? neuroGoogleRedirectUrl,
       _oauth = oauthFlow;
  @visibleForTesting
  AuthController.withGateway(
    this._source, {
    String? googleRedirectUrl,
    MobileOAuthFlow? oauthFlow,
  }) : _redirect = googleRedirectUrl ?? '',
       _oauth = oauthFlow;
  final NeuroAuthGateway _source;
  final String _redirect;
  final MobileOAuthFlow? _oauth;
  AuthPhase _phase = AuthPhase.loading;
  AuthPhase get phase => _phase;
  User? _user;
  User? get user => _user;
  String? _resolvedRole;
  String? get role => _resolvedRole;
  String? _error;
  String? get error => _error;
  String? _notice;
  String? get notice => googleError == null ? _notice : null;
  bool _busy = false;
  bool get busy => _busy;
  bool get googlePending => _oauth?.active ?? false;
  bool get googleCanCancel => _oauth?.canCancel ?? false;
  String? get googleError => _oauth?.error;
  bool _closed = false;
  int _generation = 0;
  String? _readingUid;
  Future<void>? _reading;
  DateTime? _verifiedAt;
  bool _signingOut = false;
  StreamSubscription<User?>? _subscription;
  bool get googleEnabled {
    final u = Uri.tryParse(_redirect);
    return u?.toString() == mobileOAuthCallback;
  }

  void _emit() {
    if (!_closed) notifyListeners();
  }

  void _failClosed(String msg) {
    if (_closed) return;
    _generation++;
    _reading = null;
    _readingUid = null;
    _verifiedAt = null;
    _resolvedRole = null;
    _error = msg;
    _phase = AuthPhase.error;
    _emit();
  }

  Future<void> initialize() async {
    if (_subscription != null) return;
    _oauth?.addListener(_emit);
    _subscription = _source.changes.listen(
      (event) {
        // Do not perform a profile query inside the auth SDK callback. Use the
        // currently active session, not a delayed event from a previous account.
        scheduleMicrotask(() {
          if (_closed || _signingOut) return;
          final who = _source.user;
          if (who == null && phase == AuthPhase.signedOut) return;
          if (who != null &&
              who.id == user?.id &&
              (phase == AuthPhase.signedIn || phase == AuthPhase.needsRole) &&
              _verifiedAt != null) {
            // Auth tokens change independently of app role. A same-account token
            // event is not itself a reason to tear down or re-query an exam screen.
            // Explicit refresh and account/role transitions re-read the source of truth.
            _user = who;
            return;
          }
          unawaited(refresh());
        });
      },
      onError: (Object _) {
        _failClosed(
          'Authentication could not be refreshed. Check your connection and retry.',
        );
      },
    );
    await refresh();
  }

  Future<void> refresh() => _sync();
  Future<void> _sync({bool forceNew = false}) {
    if (_closed) return Future.value();
    final who = _source.user;
    if (who == null) {
      _generation++;
      _reading = null;
      _readingUid = null;
      _verifiedAt = null;
      _user = null;
      _resolvedRole = null;
      _error = null;
      _phase = AuthPhase.signedOut;
      _emit();
      return Future.value();
    }
    if (!forceNew && _reading != null && _readingUid == who.id) {
      return _reading!;
    }
    final g = ++_generation;
    // A token refresh verifies the same account in place; it must never
    // tear down an active exam. Error/account switch still clear access.
    final keepScreen =
        who.id == _user?.id &&
        (phase == AuthPhase.signedIn || phase == AuthPhase.needsRole);
    _user = who;
    _error = null;
    if (!keepScreen) {
      _resolvedRole = null;
      _verifiedAt = null;
      _phase = AuthPhase.loading;
      _emit();
    }
    _readingUid = who.id;
    final pending = _resolve(who.id, g);
    _reading = pending;
    return pending.whenComplete(() {
      if (identical(_reading, pending)) {
        _reading = null;
        _readingUid = null;
      }
    });
  }

  Future<void> _resolve(String uid, int g) async {
    try {
      final row = await _source
          .profile(uid)
          .timeout(const Duration(seconds: 15));
      if (_closed || g != _generation || _source.user?.id != uid) return;
      if (row == null || row['role_chosen_at'] == null) {
        _resolvedRole = null;
        _phase = AuthPhase.needsRole;
      } else if (row['role'] == 'teacher' || row['role'] == 'student') {
        _resolvedRole = row['role'] as String;
        _phase = AuthPhase.signedIn;
      } else {
        _resolvedRole = null;
        _phase = AuthPhase.error;
        _error = 'This account has no supported classroom role.';
      }
      _verifiedAt = DateTime.now();
    } catch (_) {
      if (_closed || g != _generation || _source.user?.id != uid) return;
      _resolvedRole = null;
      _phase = AuthPhase.error;
      _verifiedAt = null;
      _error = 'Signed in, but the classroom role could not be loaded. Retry before opening a dashboard.';
    }
    _emit();
  }

  String _email(String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized.length > 254 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalized)) {
      throw const AuthActionException('Enter a valid email address.');
    }
    return normalized;
  }

  void _role(String value) {
    if (value != 'teacher' && value != 'student') {
      throw const AuthActionException('Choose teacher or student.');
    }
  }

  void _consent(bool accepted) {
    if (!accepted) {
      throw const AuthActionException(
        'Read and accept the NeuroClass terms and privacy notice to continue.',
      );
    }
  }

  Future<T> _act<T>(
    Future<T> Function() work, {
    bool allowSignedInCleanup = false,
  }) async {
    if (busy ||
        (googlePending &&
            !(allowSignedInCleanup &&
                _source.user != null &&
                _oauth?.phase == MobileOAuthPhase.blocked))) {
      throw const AuthActionException(
        'Another authentication request is still in progress.',
      );
    }
    _busy = true;
    _error = null;
    _notice = null;
    _emit();
    try {
      return await work();
    } catch (e) {
      final msg = e is AuthActionException
          ? e.message
          : e is AuthException
          ? _authMessage(e)
          : 'Could not complete authentication. Check your connection and try again.';
      _error = msg;
      throw AuthActionException(msg);
    } finally {
      _busy = false;
      _emit();
    }
  }

  static String _authMessage(AuthException e) {
    final text = e.message.toLowerCase();
    if (text.contains('invalid login') ||
        text.contains('invalid credentials')) {
      return 'The email or password is incorrect.';
    }
    if (text.contains('email not confirmed')) {
      return 'Confirm your email first, then sign in.';
    }
    if (text.contains('rate limit') || text.contains('too many')) {
      return 'Too many attempts. Wait before trying again.';
    }
    if (text.contains('weak password') || text.contains('characters')) {
      return 'Choose a stronger password and try again.';
    }
    return 'Authentication was not confirmed. Check your details and try again.';
  }

  Future<void> signIn(String email, String password) => _act(() async {
    if (password.isEmpty) {
      throw const AuthActionException('Enter your password.');
    }
    await _source.login(_email(email), password);
    await refresh();
  });
  Future<bool> signUp(
    String email,
    String password, {
    required String role,
    required bool consent,
    String? displayName,
  }) => _act(() async {
    _consent(consent);
    _role(role);
    if (password.length < 8) {
      throw const AuthActionException(
        'Use a password of at least eight characters.',
      );
    }
    final name = (displayName ?? '').trim();
    if (name.length > 160) {
      throw const AuthActionException(
        'Shorten the display name to 160 characters.',
      );
    }
    final confirm = await _source.signup(_email(email), password, role, name);
    if (confirm) {
      _notice = 'Check your email to confirm your account, then sign in.';
    }
    await refresh();
    return confirm;
  });
  Future<void> chooseRole(String value, {required bool consent}) =>
      _act(() async {
        _consent(consent);
        _role(value);
        if (phase != AuthPhase.needsRole || _source.user == null) {
          throw const AuthActionException(
            'Role selection is only available for a signed-in account without a confirmed role.',
          );
        }
        await _source.selectRole(value);
        await _sync(forceNew: true);
      });
  Future<void> signInWithGoogle({required bool consent}) => _act(() async {
    _consent(consent);
    if (!googleEnabled) {
      throw const AuthActionException(
        'Mobile Google sign-in is not configured. Use email and password.',
      );
    }
    if (_oauth != null) {
      await _oauth.begin(() => _source.google(_redirect));
    } else {
      await _source.google(_redirect);
    }
    _notice = 'Finish signing in in your browser and return to NeuroClass.';
  });
  Future<void> cancelGoogle() async {
    if (!busy && googleCanCancel) {
      _notice = null;
      await _oauth?.cancel();
    }
  }

  Future<void> signOut() => _act(() async {
    _signingOut = true;
    _generation++;
    _reading = null;
    _readingUid = null;
    _verifiedAt = null;
    _resolvedRole = null;
    _user = null;
    _phase = AuthPhase.loading;
    _emit();
    try {
      await _source.logout();
      await _sync(forceNew: true);
    } catch (_) {
      _failClosed('Sign-out was not confirmed. Retry or close the app.');
      rethrow;
    } finally {
      _signingOut = false;
    }
  }, allowSignedInCleanup: true);
  @override
  void dispose() {
    _closed = true;
    _generation++;
    _subscription?.cancel();
    _oauth?.removeListener(_emit);
    _source.dispose();
    super.dispose();
  }
}
