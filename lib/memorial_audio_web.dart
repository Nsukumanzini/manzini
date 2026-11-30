import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

class MemorialAudio {
  final _player = HTMLAudioElement()
    ..loop = true
    ..preload = 'auto'
    ..volume = 0.35;
  String? _url;

  Future<void> load(Uint8List bytes) async {
    final blob = Blob(
      <JSAny>[bytes.toJS].toJS,
      BlobPropertyBag(type: 'audio/mpeg'),
    );
    final url = URL.createObjectURL(blob);
    _url = url;
    _player.src = url;
  }

  Future<void> play() async {
    // Invoke play directly inside the button gesture on browsers that block autoplay.
    await _player.play().toDart;
  }

  Future<void> pause() async => _player.pause();

  Future<void> dispose() async {
    _player.pause();
    _player.removeAttribute('src');
    _player.load();
    final url = _url;
    if (url != null) URL.revokeObjectURL(url);
  }
}
