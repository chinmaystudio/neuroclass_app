// Serializes cloud acknowledgements: a slow save cannot clear a newer draft.
// The editor journals outstanding patches separately in account-scoped secure storage.
class DraftQueue {
  int revision = 0, acknowledged = 0, _epoch = 0;
  Future<void> _tail = Future<void>.value();
  bool get dirty => revision != acknowledged;
  void changed() => revision++;
  void reset() {
    _epoch++;
    revision = 0;
    acknowledged = 0;
  }

  Future<void> flush(
    Map<String, dynamic> snapshot,
    Future<void> Function(Map<String, dynamic>) save,
  ) {
    final version = revision, epoch = _epoch;
    final write = _tail.then((_) async {
      if (epoch != _epoch || version <= acknowledged) return;
      await save(snapshot);
      if (epoch == _epoch) acknowledged = version;
    });
    _tail = write.catchError((Object _) {});
    return write;
  }
}
