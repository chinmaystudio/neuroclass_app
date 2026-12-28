import 'dart:convert';
import 'dart:math';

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
  final String _writer = List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  // Shared only while work is pending. A newly opened screen for the same
  // account/class/assignment waits for the previous widget's final write.
  static final _tails = <(DraftStore, String), Future<void>>{};

  Future<T> _serial<T>(Future<T> Function() action) {
    final scope = (storage, key);
    final previous = _tails[scope] ?? Future<void>.value();
    final next = previous.then((_) => action());
    final tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _tails[scope] = tail;
    tail.then((_) {
      if (identical(_tails[scope], tail)) _tails.remove(scope);
    });
    return next;
  }

  Future<Json?> read() => _serial(() async {
    final raw = await storage.read(key);
    if (raw == null) return null;
    final item = objectOf(jsonDecode(raw));
    final timestamp = DateTime.tryParse(labelOf(item['updated']));
    if (timestamp == null ||
        DateTime.now().difference(timestamp.toLocal()).inDays >= 7) {
      // Already holding the per-key queue; don't enqueue a nested operation.
      await storage.delete(key);
      return null;
    }
    if (item['patch'] is! Map) {
      throw const FormatException('Invalid encrypted draft.');
    }
    return objectOf(item['patch']);
  });

  Future<void> write(Json patch) {
    // Capture immutable bytes now, not after a delayed prior write.
    final encoded = jsonEncode({
      'updated': DateTime.now().toUtc().toIso8601String(),
      'patch': patch,
      'writer': _writer,
    });
    return _serial(() => storage.write(key, encoded));
  }

  Future<void> clear() => _serial(() => storage.delete(key));

  /// Discard this view's queued journal writes only. A newer view sharing the
  /// account/class/assignment may already have stored a different draft.
  Future<void> discardOwned() => _serial(() async {
    final raw = await storage.read(key);
    if (raw == null) return;
    if (objectOf(jsonDecode(raw))['writer'] == _writer) {
      await storage.delete(key);
    }
  });

  /// A slow acknowledgement / older screen may clear only the exact draft it
  /// saved or the user explicitly discarded, never a newer screen's write.
  Future<void> clearIfMatches(Json patch) {
    final expected = jsonEncode(patch);
    return _serial(() async {
      final raw = await storage.read(key);
      if (raw == null) return;
      final item = objectOf(jsonDecode(raw));
      if (item['patch'] is Map &&
          jsonEncode(objectOf(item['patch'])) == expected) {
        await storage.delete(key);
      }
    });
  }
}
