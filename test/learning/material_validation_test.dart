import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuroclassmobile/features/learning/learning_api.dart';

void main() {
  LocalUpload file(String ext, String contents) => LocalUpload(
    'file.$ext',
    materialMime[ext]!,
    Uint8List.fromList(utf8.encode(contents)),
  );
  test('blocks mislabeled files before transfer', () {
    for (final ext in ['pdf', 'docx', 'json']) {
      expect(
        () => checkClassMaterial(file(ext, 'wrong format')),
        throwsFormatException,
      );
    }
    expect(() => checkClassMaterial(file('txt', '')), throwsFormatException);
    expect(
      () => checkClassMaterial(file('txt', 'a\u0000b')),
      throwsFormatException,
    );
  });
  test('accepts class notes and checks the local text budget', () {
    checkClassMaterial(file('txt', 'Course notes'));
    checkClassMaterial(file('json', '{"lecture":2}'));
    expect(
      () => checkClassMaterial(file('md', 'a' * 2000001)),
      throwsFormatException,
    );
  });
}
