import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'learning_api.dart';

abstract interface class DraftStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _SecureDraftStore implements DraftStore {
  const _SecureDraftStore();
  static const _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// A persistent copy of pending edits, scoped to one signed-in user and class.
/// Restoration is explicit: never pick a winner between phone and cloud automatically.
class DraftJournal {
  DraftJournal(this.key, {this.storage = const _SecureDraftStore()});
  final String key;
  final DraftStore storage;
  Future<void> _tail = Future.value();
  Future<Json?> read() async {
    await _tail;
    final raw = await storage.read(key);
    if (raw == null) return null;
    final item = objectOf(jsonDecode(raw));
    final timestamp = DateTime.tryParse(labelOf(item['updated']));
    if (timestamp == null ||
        DateTime.now().difference(timestamp.toLocal()).inDays >= 7) {
      await clear();
      return null;
    }
    return objectOf(item['patch']);
  }

  Future<void> _queue(Future<void> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> write(Json patch) => _queue(
    () => storage.write(
      key,
      jsonEncode({
        'updated': DateTime.now().toUtc().toIso8601String(),
        'patch': patch,
      }),
    ),
  );
  Future<void> clear() => _queue(() => storage.delete(key));
}
