import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/theme/neuro_appearance.dart';

void main() {
  test(
    'saved dark theme is restored locally and changes are persisted in order',
    () async {
      final writes = <String>[];
      final state = NeuroAppearance.withStore(
        read: () async => 'dark',
        write: (v) async {
          writes.add(v);
        },
      );
      expect(state.value, ThemeMode.system);
      await state.initialize();
      expect(state.value, ThemeMode.dark);
      final light = state.choose(ThemeMode.light);
      final device = state.choose(ThemeMode.system);
      expect(await light, isTrue);
      expect(await device, isTrue);
      expect(writes, ['light', 'system']);
      expect(state.value, ThemeMode.system);
      state.dispose();
    },
  );
  test(
    'a late stored preference never overwrites an explicit choice',
    () async {
      final saved = Completer<String?>();
      final state = NeuroAppearance.withStore(
        read: () => saved.future,
        write: (v) async {},
      );
      final init = state.initialize();
      await state.choose(ThemeMode.light);
      saved.complete('dark');
      await init;
      expect(state.value, ThemeMode.light);
      state.dispose();
    },
  );
  test(
    'unavailable storage falls back without claiming a durable save',
    () async {
      final state = NeuroAppearance.withStore(
        read: () async => throw StateError('offline'),
        write: (v) async => throw StateError('unavailable'),
      );
      await state.initialize();
      expect(state.value, ThemeMode.system);
      expect(await state.choose(ThemeMode.dark), isFalse);
      expect(state.value, ThemeMode.dark);
      state.dispose();
    },
  );
}
