import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

String _filename(String key) {
  var hash = 0xcbf29ce484222325;
  for (final byte in key.codeUnits) {
    hash = ((hash ^ byte) * 0x100000001b3) & 0x7fffffffffffffff;
  }
  return hash.toRadixString(16);
}

Future<Directory> _cacheDirectory() async {
  final root = await getApplicationSupportDirectory();
  final directory = Directory('${root.path}/family-offline-media-v1');
  await directory.create(recursive: true);
  return directory;
}

Future<void> saveOfflineMedia(String key, Uint8List bytes) async {
  final directory = await _cacheDirectory();
  final file = File('${directory.path}/${_filename(key)}.bin');
  await file.writeAsBytes(bytes, flush: true);
}

Future<Uint8List?> readOfflineMedia(String key) async {
  try {
    final directory = await _cacheDirectory();
    final file = File('${directory.path}/${_filename(key)}.bin');
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> deleteOfflineMedia(String key) async {
  try {
    final directory = await _cacheDirectory();
    final file = File('${directory.path}/${_filename(key)}.bin');
    if (await file.exists()) await file.delete();
  } catch (_) {}
}
