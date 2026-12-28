import 'dart:io';

// This is exclusively the exact newly captured camera XFile; no gallery input,
// directory traversal or recursive deletion. Images are never saved by the app.
Future<void> clearCameraCacheFile(String path) async {
  if (path.isEmpty) return;
  try {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      return;
    }
    final base = await Directory.systemTemp.resolveSymbolicLinks();
    final f = File(path);
    final actual = await f.resolveSymbolicLinks();
    if (actual.startsWith('$base${Platform.pathSeparator}')) await f.delete();
    // If a platform used a different location, leave cleanup to its provider.
  } on FileSystemException {
    /* The OS may already have removed its cache file. */
  }
}
