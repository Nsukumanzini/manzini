import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

class MemorialAudio {
  final _player = AudioPlayer();

  Future<void> load(Uint8List bytes) async {
    await _player.setReleaseMode(ReleaseMode.loop);
    await _player.setVolume(0.35);
    await _player.setSourceBytes(bytes, mimeType: 'audio/mpeg');
  }

  Future<void> play() => _player.resume();

  Future<void> pause() => _player.pause();

  Future<void> dispose() => _player.dispose();
}
