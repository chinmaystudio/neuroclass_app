import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const mobileOAuthCallback = 'neuroclass://auth/callback';

/// Accept only the exact application callback, a single unambiguous code or
/// error, and the parameters used by Supabase PKCE. Never accept session
/// tokens in a URL. The pending flow is checked separately before exchange.
bool matchesNeuroOAuthCallback(Uri incoming, String? configured) {
  if (configured != mobileOAuthCallback ||
      incoming.scheme != 'neuroclass' ||
      incoming.authority != 'auth' ||
      incoming.path != '/callback' ||
      incoming.hasFragment ||
      incoming.userInfo.isNotEmpty) {
    return false;
  }
  final query = incoming.queryParametersAll;
  const allowed = {'code', 'error', 'error_code', 'error_description', 'state'};
  if (query.entries.any(
    (p) =>
        !allowed.contains(p.key) ||
        p.value.length != 1 ||
        p.value.single.isEmpty ||
        p.value.single.length > 2048,
  )) {
    return false;
  }
  return query.containsKey('code') != query.containsKey('error');
}

enum MobileOAuthPhase { idle, opening, waiting, exchanging, cleaning, blocked }

/// One pending PKCE browser flow. SDK automatic deeplink handling is disabled
/// in bootstrap; only this coordinator can exchange a matching callback.
/// A pending marker survives a process restart, expires after ten minutes,
/// and holds no code, credential, account identity or token.
class MobileOAuthFlow extends ChangeNotifier {
  MobileOAuthFlow({
    required this.storage,
    required this.hasSession,
    required this.exchange,
    required this.clearVerifier,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const marker = 'neuroclass-mobile-oauth-deadline-v1';
  final GotrueAsyncStorage storage;
  final bool Function() hasSession;
  final Future<void> Function(String) exchange;
  final Future<void> Function() clearVerifier;
  final DateTime Function() _now;

  MobileOAuthPhase _phase = MobileOAuthPhase.idle;
  MobileOAuthPhase get phase => _phase;
  bool get active => _phase != MobileOAuthPhase.idle;
  bool get canCancel => _phase == MobileOAuthPhase.waiting;
  String? error;
  DateTime? _deadline;
  Uri? _early;
  bool _disposed = false;

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  bool get _fresh => _deadline?.isAfter(_now()) ?? false;

  Future<void> restore() async {
    try {
      final raw = await storage.getItem(key: marker);
      _deadline = raw == null ? null : DateTime.tryParse(raw);
      // Only a bounded recent marker can authorize deep links after restart.
      final recent =
          _fresh &&
          _deadline!.difference(_now()) <= const Duration(minutes: 10);
      if (!hasSession() && recent) {
        _phase = MobileOAuthPhase.waiting;
        _emit();
      } else {
        await _finish();
      }
    } catch (_) {
      _block();
    }
  }

  Future<void> begin(Future<void> Function() openBrowser) async {
    if (active || hasSession()) {
      throw StateError('Another authentication request is pending.');
    }
    _phase = MobileOAuthPhase.opening;
    error = null;
    _deadline = _now().toUtc().add(const Duration(minutes: 10));
    _emit();
    try {
      await storage.setItem(key: marker, value: _deadline!.toIso8601String());
      // Fast browser returns are buffered until the SDK has finished
      // generating its verifier and opened the browser.
      await openBrowser();
      if (_disposed) return;
      _phase = MobileOAuthPhase.waiting;
      _emit();
      final early = _early;
      _early = null;
      if (early != null) await handle(early);
    } catch (_) {
      // A callback may already have started its exchange. Never free the
      // authorization gate or PKCE verifier underneath that request.
      if (_phase == MobileOAuthPhase.waiting ||
          _phase == MobileOAuthPhase.opening) {
        await _finish();
      }
      rethrow;
    }
  }

  Future<void> cancel() async {
    if (!canCancel) return;
    await _finish(message: 'Google sign-in was cancelled. You can try again.');
  }

  Future<void> handle(Uri incoming) async {
    if (_disposed ||
        !matchesNeuroOAuthCallback(incoming, mobileOAuthCallback)) {
      return;
    }
    if (_phase == MobileOAuthPhase.opening) {
      _early ??= incoming;
      return;
    }
    if (_phase != MobileOAuthPhase.waiting) return;
    if (hasSession()) {
      await _finish();
      return;
    }
    if (!_fresh) {
      await _finish(message: 'Google sign-in expired. Start again.');
      return;
    }
    // Claim the callback synchronously before the first await; duplicate
    // delivery from an initial link and event stream cannot replay it.
    _phase = MobileOAuthPhase.exchanging;
    _emit();
    if (incoming.queryParameters.containsKey('error')) {
      await _finish(message: 'Google sign-in was not completed. Try again.');
      return;
    }
    try {
      await exchange(incoming.queryParameters['code']!);
      await _finish();
    } catch (_) {
      await _finish(
        message: 'Google sign-in could not be confirmed. Try again.',
      );
    }
  }

  void linkError() {
    // Delivery errors do not release an exchange that may be in flight.
    if (canCancel) {
      error = 'Could not receive the browser return. Cancel and try again.';
      _emit();
    }
  }

  Future<void> _finish({String? message}) async {
    _phase = MobileOAuthPhase.cleaning;
    _deadline = null;
    _early = null;
    error = message;
    _emit();
    try {
      // Delete the persisted authorization before removing SDK PKCE state.
      // Even if one cleanup fails, never allow another login in this process.
      var cleanupOk = true;
      try {
        await storage.removeItem(key: marker);
      } catch (_) {
        cleanupOk = false;
      }
      try {
        await clearVerifier();
      } catch (_) {
        cleanupOk = false;
      }
      if (!cleanupOk) {
        _block();
        return;
      }
      _phase = MobileOAuthPhase.idle;
      _emit();
    } catch (_) {
      _block();
    }
  }

  void _block() {
    _phase = MobileOAuthPhase.blocked;
    _deadline = null;
    error = 'Secure sign-in recovery could not be completed. Close and restart NeuroClass.';
    _emit();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
