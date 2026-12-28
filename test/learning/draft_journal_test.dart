import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/features/learning/draft_journal.dart';

class MemoryVault implements DraftStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String v) async {
    values[key] = v;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class DeferredVault extends MemoryVault {
  Completer<void>? writeGate;
  bool failNextWrite = false;
  int writes = 0;
  @override
  Future<void> write(String key, String value) async {
    writes++;
    final gate = writeGate;
    writeGate = null;
    if (gate != null) await gate.future;
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('fixture secure storage outage');
    }
    await super.write(key, value);
  }
}

void main() {
  test('recovery key is account/class/assignment scoped; old copy is never restored into another account', () async {
    final v = MemoryVault();
    final a = DraftJournal(
      'nc:assignment-draft:v1:userA:class:assignment',
      storage: v,
    );
    final b = DraftJournal(
      'nc:assignment-draft:v1:userB:class:assignment',
      storage: v,
    );
    await a.write({'textResponse': 'Private draft'});
    expect(await b.read(), isNull);
    expect(await a.read(), {'textResponse': 'Private draft'});
    await a.clear();
    expect(await a.read(), isNull);
  });
  test(
    'old unsent recovery expires and is removed without any cloud change',
    () async {
      final v = MemoryVault();
      v.values['key'] = jsonEncode({
        'updated': '2001-01-01T00:00:00Z',
        'patch': {'textResponse': 'Stale'},
      });
      final j = DraftJournal('key', storage: v);
      expect(await j.read(), isNull);
      expect(v.values.containsKey('key'), false);
    },
  );
  test('new view waits for delayed prior writes and stale clear never deletes newer data', () async {
    final vault = DeferredVault();
    final gate = Completer<void>();
    vault.writeGate = gate;
    final older = DraftJournal('same-key', storage: vault);
    final newer = DraftJournal('same-key', storage: vault);
    final old = {'textResponse': 'first'};
    final initial = older.write(old);
    old['textResponse'] = 'must not change queued data';
    await Future<void>.delayed(Duration.zero);
    final later = newer.write({'textResponse': 'latest'});
    final obsoleteAck = older.clearIfMatches({'textResponse': 'first'});
    final obsoleteDiscard = older.discardOwned();
    var readFinished = false;
    final read = newer.read().then((v) {
      readFinished = true;
      return v;
    });
    await Future<void>.delayed(Duration.zero);
    expect(readFinished, isFalse);
    expect(vault.writes, 1);
    gate.complete();
    await initial;
    await later;
    await obsoleteAck;
    await obsoleteDiscard;
    expect(await read, {'textResponse': 'latest'});
    await newer.discardOwned();
    expect(await newer.read(), isNull);
  });

  test('failed secure write does not poison subsequent retry', () async {
    final vault = DeferredVault()..failNextWrite = true;
    final journal = DraftJournal('same-key', storage: vault);
    await expectLater(journal.write({'textResponse': 'one'}), throwsStateError);
    await journal.write({'textResponse': 'two'});
    expect(await journal.read(), {'textResponse': 'two'});
  });
}
