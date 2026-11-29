import 'dart:convert';
import 'dart:typed_data';
import 'dart:js_interop';

@JS('ManziniOfflineMedia.put')
external JSPromise<JSBoolean> _put(JSString key, JSString bytes);

@JS('ManziniOfflineMedia.get')
external JSPromise<JSString?> _get(JSString key);

@JS('ManziniOfflineMedia.delete')
external JSPromise<JSBoolean> _delete(JSString key);

Future<void> saveOfflineMedia(String key, Uint8List bytes) async {
  await _put(key.toJS, base64Encode(bytes).toJS).toDart;
}

Future<void> deleteOfflineMedia(String key) async {
  try {
    await _delete(key.toJS).toDart;
  } catch (_) {}
}

Future<Uint8List?> readOfflineMedia(String key) async {
  try {
    final result = await _get(key.toJS).toDart;
    if (result == null) return null;
    return Uint8List.fromList(base64Decode(result.toDart));
  } catch (_) {
    return null;
  }
}
