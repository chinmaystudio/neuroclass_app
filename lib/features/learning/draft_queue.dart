// Serializes cloud acknowledgements: a slow save cannot clear a newer draft.
// The editor journals outstanding patches separately in account-scoped secure storage.
class DraftQueue {
  int revision = 0, acknowledged = 0;
  Future<void> _tail = Future<void>.value();
  bool get dirty => revision != acknowledged;
  void changed() => revision++;
  void reset() {
    revision = 0;
    acknowledged = 0;
  }

  Future<void> flush(
    Map<String, dynamic> snapshot,
    Future<void> Function(Map<String, dynamic>) save,
  ) {
    final version = revision;
    final write = _tail.then((_) async {
      if (version <= acknowledged) return;
      await save(snapshot);
      acknowledged = version;
    });
    _tail = write.catchError((Object _) {});
    return write;
  }
}
