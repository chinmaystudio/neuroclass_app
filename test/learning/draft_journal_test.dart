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
}
