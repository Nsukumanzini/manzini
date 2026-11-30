import 'dart:async';

// Match the app's Material import across Flutter SDK versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'family.dart';
import 'memorial_audio.dart';
import 'palette.dart';

class MemorialSong extends StatefulWidget {
  const MemorialSong({super.key, required this.family});

  final Family family;

  @override
  State<MemorialSong> createState() => _MemorialSongState();
}

class _MemorialSongState extends State<MemorialSong>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin<MemorialSong> {
  final _audio = MemorialAudio();
  bool _ready = false;
  bool _busy = true;
  bool _playing = false;
  bool _foreground = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await widget.family.loadMemorialSong();
      if (!mounted) return;
      await _audio.load(bytes);
      if (!mounted) return;
      _ready = true;
      if (_foreground && !widget.family.memorialSongPaused) {
        await _play(automatic: true);
      }
    } catch (_) {
      if (mounted) _error = 'The song could not load.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _play({bool automatic = false}) async {
    try {
      await _audio.play();
      if (!mounted) return;
      if (!_foreground) {
        await _audio.pause();
        return;
      }
      setState(() {
        _playing = true;
        _error = null;
      });
      if (!automatic) widget.family.memorialSongPaused = false;
    } catch (_) {
      if (mounted && !automatic) {
        setState(() => _error = 'The song could not play. Try again.');
      }
    }
  }

  Future<void> _pause() async {
    try {
      await _audio.pause();
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  Future<void> _toggle() async {
    if (!_ready) {
      await _load();
      return;
    }
    setState(() => _busy = true);
    try {
      if (_playing) {
        widget.family.memorialSongPaused = true;
        await _pause();
      } else {
        await _play();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The playback control failed. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _playing) {
      unawaited(_pause().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_audio.dispose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final action = _playing
        ? 'Pause song'
        : _ready || _error == null
        ? 'Play song'
        : 'Retry loading song';
    return Card(
      margin: const EdgeInsets.only(top: 10, bottom: 10),
      child: ListTile(
        leading: const Icon(Icons.music_note_rounded, color: accent),
        title: const Text('Lizzy’s favourite song'),
        subtitle: Text(
          _error ??
              (_busy
                  ? 'Loading…'
                  : _playing
                  ? 'Now playing'
                  : 'Tap to listen'),
        ),
        trailing: IconButton.filledTonal(
          onPressed: _busy ? null : _toggle,
          tooltip: action,
          icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
      ),
    );
  }
}
