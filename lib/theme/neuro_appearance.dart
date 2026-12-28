import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device preference only. No profile write, account ID or network request.
class NeuroAppearance extends ValueNotifier<ThemeMode> {
  static const _key = 'neuroclass.appearance.v1';
  static const _storage = FlutterSecureStorage();
  NeuroAppearance()
    : this.withStore(
        read: () => _storage.read(key: _key),
        write: (value) => _storage.write(key: _key, value: value),
      );
  @visibleForTesting
  NeuroAppearance.withStore({required this._read, required this._write})
    : super(ThemeMode.system);
  final Future<String?> Function() _read;
  final Future<void> Function(String) _write;
  Future<void>? _initial;
  Future<void> _lastWrite = Future<void>.value();
  int _revision = 0;
  Future<void> initialize() => _initial ??= _load();
  Future<void> _load() async {
    final revision = _revision;
    try {
      final saved = await _read().timeout(const Duration(seconds: 2));
      if (revision == _revision && !_closed) {
        value = switch (saved) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      }
    } catch (_) {
      /* Use the OS mode if preferences are inaccessible. */
    }
  }

  bool _closed = false;

  /// Applies immediately. False means the preference could not be confirmed on disk.
  Future<bool> choose(ThemeMode mode) async {
    if (_closed) return false;
    _revision++;
    value = mode;
    final work = _lastWrite.then((_) => _write(mode.name));
    _lastWrite = work.catchError((Object _) {});
    try {
      await work.timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

final neuroAppearance = NeuroAppearance();
