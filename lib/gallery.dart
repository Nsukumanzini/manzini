import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'offline_media.dart' as offline_media;

import 'family.dart';
import 'memorial_song.dart';
import 'palette.dart';
import 'text_entry.dart';

Future<void> pickFamilyPhoto(Family family, {required bool avatar}) async {
  final bytes = await selectFamilyPhoto(avatar: avatar);
  if (bytes != null) await family.uploadPhoto(bytes, avatar: avatar);
}

Future<Uint8List?> selectFamilyPhoto({required bool avatar}) async {
  try {
    final size = avatar ? 480.0 : 1600.0;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
      maxWidth: size,
      maxHeight: size,
      imageQuality: avatar ? 84 : 82,
    );
    if (picked == null) return null;
    if (await picked.length() > 12 * 1024 * 1024) {
      throw const ApiFailure('Choose a photo smaller than 12 MB.');
    }
    return await picked.readAsBytes();
  } on ApiFailure {
    rethrow;
  } catch (_) {
    throw const ApiFailure(
      'Could not open that photo. Try a JPEG, PNG, or WebP.',
    );
  }
}

Future<List<Uint8List>> pickGalleryPhotos() async {
  final chosen = await ImagePicker().pickMultiImage(
    limit: 10,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 86,
    requestFullMetadata: false,
  );
  if (chosen.length > 10) {
    throw const ApiFailure('Choose up to 10 photos at a time.');
  }
  final images = <Uint8List>[];
  for (final photo in chosen) {
    if (await photo.length() > 12 * 1024 * 1024) {
      throw const ApiFailure('Choose photos smaller than 12 MB each.');
    }
    images.add(await photo.readAsBytes());
  }
  return images;
}

class GalleryView extends StatefulWidget {
  const GalleryView({super.key, required this.family});
  final Family family;
  @override
  State<GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<GalleryView> {
  bool selecting = false;
  bool loadingAll = false;

  Future<void> showAllPhotos() async {
    if (loadingAll) return;
    setState(() => loadingAll = true);
    try {
      while (widget.family.morePhotos) {
        final before = widget.family.photos.length;
        await widget.family.loadPhotos(older: true);
        if (widget.family.photos.length == before) break;
      }
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => _GalleryAllDialog(family: widget.family),
      );
    } finally {
      if (mounted) setState(() => loadingAll = false);
    }
  }

  Future<void> newPost() async {
    if (selecting) return;
    setState(() => selecting = true);
    try {
      final images = await pickGalleryPhotos();
      if (!mounted || images.isEmpty) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _ComposePost(family: widget.family, images: images),
        ),
      );
    } catch (error) {
      if (mounted) {
        _galleryNotice(
          context,
          error is ApiFailure ? error.message : 'Could not open those photos.',
        );
      }
    } finally {
      if (mounted) setState(() => selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: RefreshIndicator(
          onRefresh: () async {
            await Future.wait([family.loadPhotos(), family.loadMemorial()]);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Family gallery',
                      style: TextStyle(
                        fontSize: 31,
                        height: 1.1,
                        letterSpacing: -1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: family.photos.isEmpty || loadingAll
                        ? null
                        : showAllPhotos,
                    tooltip: loadingAll
                        ? 'Loading all photos'
                        : 'View all photos',
                    icon: loadingAll
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.grid_view_rounded),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: selecting ? null : newPost,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(selecting ? 'Opening…' : 'New post'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _MemorialCard(family: family),
              MemorialSong(key: ValueKey(family.me?.userId), family: family),
              if (family.galleryError case final message?)
                ListTile(
                  title: Text(message),
                  trailing: TextButton(
                    onPressed: family.loadPhotos,
                    child: const Text('Retry'),
                  ),
                )
              else if (family.galleryLoading && family.photos.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(26),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (family.photos.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.photo_library_outlined),
                    title: Text('Share the first family moment.'),
                  ),
                ),
              for (final post in family.photos)
                Padding(
                  key: ValueKey(post.id),
                  padding: const EdgeInsets.only(top: 14),
                  child: PhotoCard(
                    photo: post,
                    family: family,
                    onOpen: (index) => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => GalleryPhotoViewer(
                          family: family,
                          paths: family.photos
                              .expand((photo) => photo.paths)
                              .toList(),
                          initialPath: post.paths[index],
                          authors: List.filled(post.paths.length, post.author),
                        ),
                      ),
                    ),
                    onViewAll: showAllPhotos,
                  ),
                ),
              if (family.morePhotos)
                Center(
                  child: TextButton(
                    onPressed: family.galleryLoading
                        ? null
                        : () => family.loadPhotos(older: true),
                    child: const Text('Load earlier posts'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

void _galleryNotice(BuildContext context, String message) =>
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));

class _ComposePost extends StatefulWidget {
  const _ComposePost({required this.family, required this.images});
  final Family family;
  final List<Uint8List> images;
  @override
  State<_ComposePost> createState() => _ComposePostState();
}

class _ComposePostState extends State<_ComposePost> {
  final caption = TextEditingController();
  bool publishing = false;

  Future<void> publish() async {
    if (publishing) return;
    dismissAppKeyboard(context);
    setState(() => publishing = true);
    try {
      await widget.family.uploadPost(widget.images, caption.text.trim());
      if (mounted) Navigator.pop(context);
    } on ApiFailure catch (error) {
      if (mounted) _galleryNotice(context, error.message);
    } finally {
      if (mounted) setState(() => publishing = false);
    }
  }

  @override
  void dispose() {
    caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New family post')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SizedBox(
                height: 132,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.images.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(
                      widget.images[i],
                      width: 132,
                      height: 132,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              AppTextField(
                controller: caption,
                readOnly: publishing,
                minLines: 2,
                maxLines: 5,
                maxLength: 2200,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Write a caption'),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: publishing ? null : publish,
                child: Text(publishing ? 'Publishing…' : 'Share post'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _MemorialCard extends StatefulWidget {
  const _MemorialCard({required this.family});
  final Family family;

  @override
  State<_MemorialCard> createState() => _MemorialCardState();
}

class _MemorialCardState extends State<_MemorialCard> {
  int position = 0;
  Timer? timer;
  bool paused = false;
  bool viewing = false;
  bool reduceMotion = false;
  String? primedImage;

  List<String> get paths => widget.family.memorialPaths;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion = MediaQuery.disableAnimationsOf(context);
    scheduleSlide();
  }

  void scheduleSlide() {
    if (paused || viewing || reduceMotion || paths.length < 2) {
      timer?.cancel();
      timer = null;
      return;
    }
    timer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (ModalRoute.of(context)?.isCurrent ?? true) advance(1);
    });
  }

  void advance(int offset) {
    if (paths.length < 2) return;
    setState(() => position = (position + offset) % paths.length);
  }

  Future<void> viewPhotos(String path) async {
    setState(() => viewing = true);
    scheduleSlide();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GalleryPhotoViewer(
          family: widget.family,
          paths: paths,
          initialPath: path,
          memorial: true,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => viewing = false);
    scheduleSlide();
  }

  @override
  void didUpdateWidget(covariant _MemorialCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (position >= paths.length) position = 0;
    scheduleSlide();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    final path = paths.isEmpty ? null : paths[position];
    if (path == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: AspectRatio(
          aspectRatio: 2.8,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xff167daf), Color(0xff0b4d83), ink],
                  ),
                ),
              ),
              const Positioned(
                top: 34,
                right: 26,
                child: Row(
                  children: [
                    Text('🕊️', style: TextStyle(fontSize: 28)),
                    SizedBox(width: 8),
                    Text('🕊️', style: TextStyle(fontSize: 22)),
                  ],
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 18,
                child: Text(
                  family.memorialError ?? 'In loving memory',
                  style: const TextStyle(
                    color: paper,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (family.memorialError != null)
                Positioned(
                  top: 8,
                  left: 8,
                  child: IconButton.filledTonal(
                    tooltip: 'Retry memorial photos',
                    onPressed: family.loadMemorial,
                    icon: const Icon(Icons.refresh),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (paths.length > 1) {
      final next = family.imageUrl(paths[(position + 1) % paths.length]);
      if (next != null && next != primedImage) {
        primedImage = next;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && primedImage == next) {
            unawaited(
              precacheImage(NetworkImage(next), context, onError: (_, _) {}),
            );
          }
        });
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 204),
        child: AspectRatio(
          aspectRatio: 1.65,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xff167daf), Color(0xff0b4d83), ink],
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: SizedBox.expand(
                  key: ValueKey(path),
                  child: NetworkPhoto(
                    url: family.imageUrl(path),
                    offlineKey: family.offlineImageKey(path, memorial: true),
                    alignment: const Alignment(0, -0.38),
                  ),
                ),
              ),
              const Positioned(
                top: 10,
                left: 14,
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(Colors.white, BlendMode.srcIn),
                  child: Text('🕊️  🕊️', style: TextStyle(fontSize: 22)),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: [0, 0.68],
                    colors: [Color(0xe1092441), Color(0x00092441)],
                  ),
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 17,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'In loving memory',
                      style: TextStyle(
                        color: paper,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Text('Lizzy', style: TextStyle(color: paper)),
                  ],
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => viewPhotos(path),
                  child: Semantics(label: 'View Lizzy’s memorial photos'),
                ),
              ),
              if (paths.length > 1)
                Positioned(
                  top: 9,
                  right: 10,
                  child: Row(
                    children: [
                      if (!reduceMotion)
                        IconButton.filledTonal(
                          tooltip: paused
                              ? 'Play slideshow'
                              : 'Pause slideshow',
                          onPressed: () {
                            setState(() => paused = !paused);
                            scheduleSlide();
                          },
                          icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                        ),
                      IconButton.filledTonal(
                        tooltip: 'Next memorial photo',
                        onPressed: () {
                          timer?.cancel();
                          timer = null;
                          advance(1);
                          scheduleSlide();
                        },
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhotoCard extends StatefulWidget {
  const PhotoCard({
    super.key,
    required this.photo,
    required this.family,
    required this.onOpen,
    required this.onViewAll,
  });
  final FamilyPhoto photo;
  final Family family;
  final ValueChanged<int> onOpen;
  final VoidCallback onViewAll;
  @override
  State<PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<PhotoCard> {
  int selected = 0;
  bool reacting = false;

  Future<void> react() async {
    if (reacting) return;
    setState(() => reacting = true);
    try {
      await widget.family.reactToPhoto(widget.photo);
    } on ApiFailure catch (error) {
      if (mounted) _galleryNotice(context, error.message);
    } finally {
      if (mounted) setState(() => reacting = false);
    }
  }

  Future<void> menu(String action) async {
    if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Delete this post?'),
          content: const Text(
            'Its photos, likes and comments will be removed from the family feed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete post'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      try {
        await widget.family.deletePost(widget.photo);
      } on ApiFailure catch (error) {
        if (mounted) _galleryNotice(context, error.message);
      }
    } else {
      final reason = await Navigator.of(
        context,
      ).push<String>(MaterialPageRoute(builder: (_) => const _ReportPost()));
      if (reason == null || !mounted) return;
      try {
        await widget.family.reportPost(widget.photo, reason);
        if (mounted) _galleryNotice(context, 'Report sent to the organizer.');
      } catch (error) {
        if (mounted) {
          _galleryNotice(
            context,
            error is ApiFailure ? error.message : 'Could not send the report.',
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final paths = photo.paths;
    final liked = photo.reactions.contains(widget.family.me?.id);
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(photo.createdAt.toLocal());
    final author = widget.family.accounts
        .where((member) => member.id == photo.memberId)
        .firstOrNull;
    final avatar = widget.family.imageUrl(author?.avatarPath);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(21),
        side: const BorderSide(color: edge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: waterTint,
              foregroundColor: accent,
              backgroundImage: avatar == null ? null : NetworkImage(avatar),
              child: avatar == null
                  ? Text(
                      photo.author.isEmpty
                          ? '?'
                          : photo.author.substring(0, 1).toUpperCase(),
                    )
                  : null,
            ),
            title: Text(
              photo.author,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(date),
            trailing: PopupMenuButton<String>(
              tooltip: 'Post options',
              onSelected: menu,
              itemBuilder: (_) => [
                if (photo.memberId == widget.family.me?.id)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete post'),
                  )
                else
                  const PopupMenuItem(
                    value: 'report',
                    child: Text('Report post'),
                  ),
              ],
            ),
          ),
          if (photo.caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 1, 14, 12),
              child: Text(
                photo.caption,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
            ),
          _PhotoCollage(
            family: widget.family,
            paths: paths,
            onOpen: widget.onOpen,
            onViewAll: widget.onViewAll,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
            child: Row(
              children: [
                IconButton(
                  tooltip: liked ? 'Unlike post' : 'Like post',
                  onPressed: reacting ? null : react,
                  icon: Icon(
                    liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: liked ? const Color(0xffba386b) : ink,
                  ),
                ),
                if (photo.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text('${photo.reactions.length}'),
                  ),
                IconButton(
                  tooltip: 'Photo comments',
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => PhotoCommentsPage(
                        family: widget.family,
                        photo: photo,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.mode_comment_outlined),
                ),
                if (photo.commentCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: Text('${photo.commentCount}'),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Download image',
                  onPressed: () =>
                      saveGalleryPhoto(context, widget.family, paths[selected]),
                  icon: const Icon(Icons.download_outlined),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoCollage extends StatelessWidget {
  const _PhotoCollage({
    required this.family,
    required this.paths,
    required this.onOpen,
    required this.onViewAll,
  });

  final Family family;
  final List<String> paths;
  final ValueChanged<int> onOpen;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final shown = paths.length.clamp(1, 4);
    Widget tile(int index) => InkWell(
      onTap: () => onOpen(index),
      child: Semantics(
        label: 'Open photo ${index + 1}',
        button: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetworkPhoto(
              url: family.imageUrl(paths[index]),
              offlineKey: family.offlineImageKey(paths[index]),
            ),
            if (paths.length > 4 && index == 3)
              Material(
                color: const Color(0x990b0911),
                child: InkWell(
                  onTap: onViewAll,
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: 'View all ${paths.length} photos',
                      child: Text(
                        'View all\n${paths.length} photos',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: paper,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (shown == 1) {
      return AspectRatio(aspectRatio: 4 / 3, child: tile(0));
    }
    return AspectRatio(
      aspectRatio: 1,
      child: GridView.count(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        crossAxisCount: 2,
        mainAxisSpacing: 3,
        crossAxisSpacing: 3,
        children: [
          for (var index = 0; index < 4; index++)
            index < shown ? tile(index) : const SizedBox.shrink(),
        ],
      ),
    );
  }
}

class _GalleryAllDialog extends StatelessWidget {
  const _GalleryAllDialog({required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) {
    final photos = [
      for (final post in family.photos)
        for (final path in post.paths) (path: path, author: post.author),
    ];
    final paths = [for (final photo in photos) photo.path];
    final authors = [for (final photo in photos) photo.author];
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: ColoredBox(color: const Color(0xcfeef8ff)),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'All family photos',
                          style: TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close photos',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 6,
                          mainAxisSpacing: 6,
                        ),
                    itemCount: photos.length,
                    itemBuilder: (context, index) {
                      final item = photos[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => GalleryPhotoViewer(
                              family: family,
                              paths: paths,
                              initialPath: item.path,
                              authors: authors,
                            ),
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: NetworkPhoto(
                            url: family.imageUrl(item.path),
                            offlineKey: family.offlineImageKey(item.path),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportPost extends StatefulWidget {
  const _ReportPost();
  @override
  State<_ReportPost> createState() => _ReportPostState();
}

class _ReportPostState extends State<_ReportPost> {
  final reason = TextEditingController();
  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report post')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Tell the organizer what needs attention.'),
          const SizedBox(height: 12),
          AppTextField(
            controller: reason,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: reason,
            builder: (_, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, value.text.trim()),
              child: const Text('Send report'),
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> saveGalleryPhoto(
  BuildContext context,
  Family family,
  String path, {
  bool memorial = false,
}) async {
  try {
    final bytes = await family.downloadFamilyImage(path, memorial: memorial);
    final ext = path.split('.').last;
    final mime = ext == 'jpg' ? 'image/jpeg' : 'image/$ext';
    await FilePicker.saveFile(
      fileName: 'Manzini-${path.split('/').last}',
      bytes: bytes,
      mimeType: mime,
    );
  } catch (_) {
    if (context.mounted) {
      _galleryNotice(context, 'Could not download this photo.');
    }
  }
}

class GalleryPhotoViewer extends StatefulWidget {
  const GalleryPhotoViewer({
    super.key,
    required this.family,
    required this.paths,
    required this.initialPath,
    this.memorial = false,
    this.authors = const [],
  });
  final Family family;
  final List<String> paths;
  final String initialPath;
  final bool memorial;
  final List<String> authors;
  @override
  State<GalleryPhotoViewer> createState() => _GalleryPhotoViewerState();
}

class _GalleryPhotoViewerState extends State<GalleryPhotoViewer> {
  late final paths = List<String>.of(widget.paths);
  late int index = max(0, paths.indexOf(widget.initialPath));
  late final controller = PageController(initialPage: index);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: AppBar(
      backgroundColor: ink,
      foregroundColor: paper,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${index + 1} of ${paths.length}'),
          if (index < widget.authors.length)
            Text(
              'Posted by ${widget.authors[index]}',
              style: const TextStyle(fontSize: 12),
            ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Download image',
          onPressed: () => saveGalleryPhoto(
            context,
            widget.family,
            paths[index],
            memorial: widget.memorial,
          ),
          icon: const Icon(Icons.download_rounded),
        ),
      ],
    ),
    body: SafeArea(
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: controller,
            itemCount: paths.length,
            onPageChanged: (i) => setState(() => index = i),
            itemBuilder: (_, i) => Center(
              child: InteractiveViewer(
                child: NetworkPhoto(
                  url: widget.family.imageUrl(paths[i]),
                  offlineKey: widget.family.offlineImageKey(paths[i]),
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          if (index > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton.filledTonal(
                tooltip: 'Previous photo',
                onPressed: () => controller.previousPage(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
            ),
          if (index + 1 < paths.length)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton.filledTonal(
                tooltip: 'Next photo',
                onPressed: () => controller.nextPage(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ),
        ],
      ),
    ),
  );
}

class NetworkPhoto extends StatefulWidget {
  const NetworkPhoto({
    super.key,
    required this.url,
    this.offlineKey,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String? url;
  final String? offlineKey;
  final BoxFit fit;
  final Alignment alignment;

  @override
  State<NetworkPhoto> createState() => _NetworkPhotoState();
}

class _NetworkPhotoState extends State<NetworkPhoto> {
  Uint8List? bytes;

  @override
  void initState() {
    super.initState();
    _readLocal();
  }

  @override
  void didUpdateWidget(covariant NetworkPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.offlineKey != widget.offlineKey) _readLocal();
  }

  Future<void> _readLocal() async {
    final key = widget.offlineKey;
    if (mounted) setState(() => bytes = null);
    if (key == null) return;
    final saved = await offline_media.readOfflineMedia(key);
    if (mounted && saved != null) setState(() => bytes = saved);
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.url;
    final local = bytes;
    if (address != null) {
      return Image.network(
        address,
        fit: widget.fit,
        alignment: widget.alignment,
        errorBuilder: (context, _, _) => local == null
            ? const Center(child: Icon(Icons.broken_image_outlined))
            : Image.memory(local, fit: widget.fit, alignment: widget.alignment),
      );
    }
    return local == null
        ? const Center(child: Icon(Icons.image_outlined, color: muted))
        : Image.memory(local, fit: widget.fit, alignment: widget.alignment);
  }
}

class PhotoCommentsPage extends StatefulWidget {
  const PhotoCommentsPage({
    super.key,
    required this.family,
    required this.photo,
  });

  final Family family;
  final FamilyPhoto photo;

  @override
  State<PhotoCommentsPage> createState() => _PhotoCommentsPageState();
}

class _PhotoCommentsPageState extends State<PhotoCommentsPage> {
  final draft = TextEditingController();
  List<PhotoComment> comments = [];
  bool loading = false;
  bool sending = false;
  bool refreshAgain = false;
  late int revision = widget.family.commentsRevision;
  String? error;

  @override
  void initState() {
    super.initState();
    widget.family.addListener(onFamilyChange);
    refresh();
  }

  void onFamilyChange() {
    if (revision == widget.family.commentsRevision) return;
    revision = widget.family.commentsRevision;
    if (loading) {
      refreshAgain = true;
    } else {
      refresh();
    }
  }

  Future<void> refresh() async {
    if (loading) {
      refreshAgain = true;
      return;
    }
    setState(() => loading = true);
    try {
      final result = await widget.family.loadPhotoComments(widget.photo.id);
      if (!mounted) return;
      setState(() {
        comments = result;
        error = null;
      });
      if (result.isNotEmpty) {
        await widget.family.markRead('comments', result.last.id);
      }
    } catch (_) {
      if (mounted) setState(() => error = 'Could not load comments.');
    } finally {
      if (mounted) {
        setState(() => loading = false);
        if (refreshAgain) {
          refreshAgain = false;
          refresh();
        }
      }
    }
  }

  Future<void> send() async {
    final original = draft.text;
    final body = original.trim();
    if (sending || body.isEmpty) return;
    setState(() => sending = true);
    try {
      await widget.family.postPhotoComment(widget.photo.id, body);
      if (!mounted) return;
      if (draft.text == original) draft.clear();
      if (loading) {
        refreshAgain = true;
      } else {
        await refresh();
      }
    } on ApiFailure catch (failure) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  void dispose() {
    widget.family.removeListener(onFamilyChange);
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.family.imageUrl(widget.photo.path);
    return Scaffold(
      appBar: AppBar(title: const Text('Photo comments')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      children: [
                        if (address != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: SizedBox(
                              height: 190,
                              child: NetworkPhoto(
                                url: address,
                                offlineKey: widget.family.offlineImageKey(
                                  widget.photo.path,
                                ),
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Shared by ${widget.photo.author}',
                            style: const TextStyle(
                              color: muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (loading && comments.isEmpty)
                          const LinearProgressIndicator(),
                        if (error case final message?)
                          ListTile(
                            title: Text(message),
                            trailing: TextButton(
                              onPressed: loading ? null : refresh,
                              child: const Text('Retry'),
                            ),
                          )
                        else if (!loading && comments.isEmpty)
                          const ListTile(
                            title: Text('Be the first to comment.'),
                          ),
                        for (final comment in comments)
                          Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            color: paper,
                            child: ListTile(
                              title: Text(
                                comment.author,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(comment.body),
                              trailing: Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatShortDate(comment.createdAt.toLocal()),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: muted,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: edge),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: AppTextField(
                          controller: draft,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 1000,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => send(),
                          decoration: const InputDecoration(
                            labelText: 'Write a comment',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ValueListenableBuilder(
                        valueListenable: draft,
                        builder: (_, value, _) => IconButton.filled(
                          tooltip: 'Post comment',
                          onPressed: sending || value.text.trim().isEmpty
                              ? null
                              : send,
                          icon: sending
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.send_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
