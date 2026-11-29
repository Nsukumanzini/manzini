import 'dart:async';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import 'family.dart';
import 'palette.dart';
import 'text_entry.dart';

const _maxFile = 25 * 1024 * 1024;

(String, String) _fileType(String name) =>
    switch (name.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => ('image', 'image/jpeg'),
      'png' => ('image', 'image/png'),
      'webp' => ('image', 'image/webp'),
      'gif' => ('image', 'image/gif'),
      'mp4' || 'm4v' => ('video', 'video/mp4'),
      'mov' => ('video', 'video/quicktime'),
      'webm' => ('video', 'video/webm'),
      'mp3' => ('voice', 'audio/mpeg'),
      'wav' => ('voice', 'audio/wav'),
      'm4a' => ('voice', 'audio/mp4'),
      'ogg' => ('voice', 'audio/ogg'),
      _ => ('file', 'application/octet-stream'),
    };

String _safeName(String input) {
  final name = input.split(RegExp(r'[/\\]')).last.trim();
  return name.isEmpty
      ? 'Family attachment'
      : String.fromCharCodes(name.runes.take(180));
}

class ChatFileButton extends StatefulWidget {
  const ChatFileButton({
    super.key,
    required this.attach,
    required this.enabled,
  });
  final ValueChanged<UploadAttachment> attach;
  final bool enabled;
  @override
  State<ChatFileButton> createState() => _ChatFileButtonState();
}

class _ChatFileButtonState extends State<ChatFileButton> {
  AudioRecorder? recorder;
  bool recording = false;
  bool working = false;
  Timer? recorderTimer;

  void feedback(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> choose(String kind) async {
    if (working || !widget.enabled) return;
    dismissAppKeyboard(context);
    setState(() => working = true);
    try {
      if (kind == 'voice') {
        final audio = recorder ??= AudioRecorder();
        if (!await audio.hasPermission()) {
          throw const ApiFailure(
            'Allow microphone access to record a voice note.',
          );
        }
        if (!mounted) return;
        final path = kIsWeb
            ? ''
            : '${(await getTemporaryDirectory()).path}/voice-${DateTime.now().microsecondsSinceEpoch}.wav';
        await audio.start(
          const RecordConfig(
            encoder: AudioEncoder.wav,
            sampleRate: 16000,
            numChannels: 1,
          ),
          path: path,
        );
        if (!mounted) {
          await audio.cancel();
          return;
        }
        setState(() => recording = true);
        recorderTimer = Timer(
          const Duration(minutes: 2),
          () => unawaited(finish()),
        );
        return;
      }
      if (kind == 'document') {
        final picked = await FilePicker.pickFiles();
        if (picked.isEmpty) return;
        final file = picked.first;
        if ((await file.length() ?? 0) > _maxFile) {
          throw const ApiFailure('Choose a file under 25 MB.');
        }
        final bytes = await file.readAsBytes();
        attach(file.name, bytes);
        return;
      }
      final picker = ImagePicker();
      final media = kind == 'photo'
          ? await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 1800,
              imageQuality: 86,
              requestFullMetadata: false,
            )
          : await picker.pickVideo(source: ImageSource.gallery);
      if (media == null) return;
      if (await media.length() > _maxFile) {
        throw const ApiFailure('Choose a file under 25 MB.');
      }
      attach(media.name, await media.readAsBytes());
    } catch (error) {
      if (mounted) {
        feedback(
          error is ApiFailure
              ? error.message
              : 'Could not open the attachment.',
        );
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  void attach(String name, Uint8List bytes) {
    if (!mounted) return;
    if (bytes.isEmpty || bytes.length > _maxFile) {
      throw const ApiFailure('Choose a non-empty file under 25 MB.');
    }
    final (kind, type) = _fileType(name);
    widget.attach(UploadAttachment(_safeName(name), bytes, kind, type));
  }

  Future<void> finish() async {
    if (!mounted || !recording || working) return;
    recorderTimer?.cancel();
    setState(() {
      working = true;
      recording = false;
    });
    try {
      final path = await recorder!.stop();
      if (path != null) {
        attach('Voice note.wav', await XFile(path).readAsBytes());
      }
    } catch (_) {
      if (mounted) feedback('Could not save the voice note.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    recorderTimer?.cancel();
    final audio = recorder;
    if (audio != null) unawaited(audio.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (recording) {
      return IconButton.filledTonal(
        tooltip: 'Finish voice note',
        onPressed: finish,
        style: IconButton.styleFrom(foregroundColor: Colors.red.shade700),
        icon: const Icon(Icons.stop_circle_outlined),
      );
    }
    return PopupMenuButton<String>(
      tooltip: 'Add attachment',
      enabled: widget.enabled && !working,
      onSelected: choose,
      icon: working
          ? const SizedBox.square(
              dimension: 19,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.add_circle_outline_rounded, color: accent),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: 'photo',
          child: ListTile(
            leading: Icon(Icons.image_outlined),
            title: Text('Photo'),
          ),
        ),
        PopupMenuItem(
          value: 'video',
          child: ListTile(
            leading: Icon(Icons.videocam_outlined),
            title: Text('Video'),
          ),
        ),
        PopupMenuItem(
          value: 'document',
          child: ListTile(
            leading: Icon(Icons.attach_file_rounded),
            title: Text('File or document'),
          ),
        ),
        PopupMenuItem(
          value: 'voice',
          child: ListTile(
            leading: Icon(Icons.mic_none_rounded),
            title: Text('Record voice note'),
          ),
        ),
      ],
    );
  }
}

class ChatAttachmentTile extends StatelessWidget {
  const ChatAttachmentTile({
    super.key,
    required this.family,
    required this.file,
    required this.mine,
  });
  final Family family;
  final ChatAttachment file;
  final bool mine;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () {
      if (file.kind == 'file') {
        unawaited(_download(context, family, file));
      } else {
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => _ChatMediaPage(family: family, file: file),
          ),
        );
      }
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(switch (file.kind) {
            'image' => Icons.image_outlined,
            'video' => Icons.play_circle_outline,
            'voice' => Icons.mic_none_rounded,
            _ => Icons.description_outlined,
          }, color: mine ? paper : accent),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              file.name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: mine ? paper : ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Icon(
            file.kind == 'file'
                ? Icons.download_outlined
                : Icons.chevron_right_rounded,
            size: 19,
            color: mine ? paper : accent,
          ),
        ],
      ),
    ),
  );
}

Future<void> _download(
  BuildContext context,
  Family family,
  ChatAttachment file,
) async {
  try {
    final bytes = await family.downloadAttachment(file);
    await FilePicker.saveFile(
      fileName: _safeName(file.name),
      bytes: bytes,
      mimeType: _fileType(file.name).$2,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not download the attachment.')),
      );
    }
  }
}

class _ChatMediaPage extends StatefulWidget {
  const _ChatMediaPage({required this.family, required this.file});
  final Family family;
  final ChatAttachment file;
  @override
  State<_ChatMediaPage> createState() => _ChatMediaPageState();
}

class _ChatMediaPageState extends State<_ChatMediaPage> {
  VideoPlayerController? video;
  AudioPlayer? audio;
  late final Future<String> url = load();
  late final Future<Uint8List> localImage = widget.family.downloadAttachment(
    widget.file,
  );

  Future<String> load() async {
    final address = await widget.family.attachmentUrl(widget.file);
    if (widget.file.kind == 'image') {
      unawaited(localImage.catchError((_) => Uint8List(0)));
    }
    if (!mounted) return address;
    if (widget.file.kind == 'video') {
      final player = VideoPlayerController.networkUrl(Uri.parse(address));
      video = player;
      await player.initialize();
    }
    return address;
  }

  @override
  void dispose() {
    if (video case final player?) unawaited(player.dispose());
    if (audio case final player?) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.file.name),
      actions: [
        IconButton(
          tooltip: 'Download attachment',
          onPressed: () => _download(context, widget.family, widget.file),
          icon: const Icon(Icons.download_outlined),
        ),
      ],
    ),
    body: Center(
      child: FutureBuilder(
        future: url,
        builder: (context, state) {
          if (state.hasError) {
            if (widget.file.kind == 'image') {
              return FutureBuilder<Uint8List>(
                future: localImage,
                builder: (context, saved) => saved.data == null
                    ? const Text(
                        'Could not preview this image. You can download it.',
                      )
                    : InteractiveViewer(
                        child: Image.memory(saved.data!, fit: BoxFit.contain),
                      ),
              );
            }
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Could not preview this attachment. You can download it.',
              ),
            );
          }
          if (!state.hasData) return const CircularProgressIndicator();
          final address = state.data!;
          if (widget.file.kind == 'image') {
            return InteractiveViewer(
              child: Image.network(
                address,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => FutureBuilder<Uint8List>(
                  future: localImage,
                  builder: (context, saved) => saved.data == null
                      ? const Text('Could not preview this image.')
                      : Image.memory(saved.data!, fit: BoxFit.contain),
                ),
              ),
            );
          }
          if (video case final player?) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: player.value.aspectRatio,
                  child: VideoPlayer(player),
                ),
                ValueListenableBuilder(
                  valueListenable: player,
                  builder: (_, value, _) => IconButton.filled(
                    tooltip: value.isPlaying ? 'Pause video' : 'Play video',
                    onPressed: () =>
                        value.isPlaying ? player.pause() : player.play(),
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                ),
              ],
            );
          }
          final player = audio ??= AudioPlayer();
          return StreamBuilder(
            stream: player.onPlayerStateChanged,
            builder: (context, state) {
              final playing = state.data == PlayerState.playing;
              return FilledButton.icon(
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                label: Text(playing ? 'Pause audio' : 'Play audio'),
                onPressed: () async {
                  try {
                    if (playing) {
                      await player.pause();
                    } else if (state.data == PlayerState.paused) {
                      await player.resume();
                    } else {
                      await player.play(UrlSource(address));
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not play this audio.'),
                        ),
                      );
                    }
                  }
                },
              );
            },
          );
        },
      ),
    ),
  );
}
