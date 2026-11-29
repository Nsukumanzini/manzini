import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'family.dart';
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

class GalleryView extends StatefulWidget {
  const GalleryView({super.key, required this.family});

  final Family family;

  @override
  State<GalleryView> createState() => _GalleryViewState();
}

class _GalleryViewState extends State<GalleryView> {
  bool uploading = false;

  Future<void> upload() async {
    if (uploading) return;
    setState(() => uploading = true);
    try {
      await pickFamilyPhoto(widget.family, avatar: false);
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    final photos = family.photos;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = switch (constraints.maxWidth) {
          >= 900 => 4,
          >= 620 => 3,
          _ => 2,
        };
        return CustomScrollView(
          key: const PageStorageKey('gallery-scroll'),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    runSpacing: 12,
                    spacing: 18,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Family gallery',
                        style: TextStyle(
                          fontSize: 34,
                          letterSpacing: -1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: uploading ? null : upload,
                        icon: Icon(
                          uploading
                              ? Icons.hourglass_top
                              : Icons.add_photo_alternate_outlined,
                        ),
                        label: Text(uploading ? 'Uploading…' : 'Add photo'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  const GalleryBanner(),
                  const SizedBox(height: 23),
                  Row(
                    children: [
                      Text(
                        photos.isEmpty ? 'Photos' : 'Recent photos',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (family.galleryLoading && photos.isNotEmpty)
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (family.galleryError case final error?)
                    Row(
                      children: [
                        Expanded(child: Text(error)),
                        TextButton(
                          onPressed: () => family.loadPhotos(),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (photos.isEmpty)
              SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.all(29),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: paper,
                    border: Border.all(color: edge),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: family.galleryLoading
                      ? const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Column(
                          children: [
                            const Icon(
                              Icons.photo_library_outlined,
                              color: accent,
                              size: 30,
                            ),
                            const SizedBox(height: 10),
                            const Text('Add your first family photo.'),
                          ],
                        ),
                ),
              )
            else
              SliverGrid.builder(
                itemCount: photos.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  mainAxisExtent: constraints.maxWidth < 450 ? 165 : 216,
                ),
                itemBuilder: (context, i) => PhotoCard(
                  key: ValueKey(photos[i].id),
                  photo: photos[i],
                  family: family,
                  url: family.imageUrl(photos[i].path),
                ),
              ),
            if (family.morePhotos)
              SliverToBoxAdapter(
                child: Align(
                  alignment: Alignment.center,
                  child: TextButton(
                    onPressed: family.galleryLoading
                        ? null
                        : () => family.loadPhotos(older: true),
                    child: const Text('Load more photos'),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        );
      },
    );
  }
}

class GalleryBanner extends StatelessWidget {
  const GalleryBanner({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 520;
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: compact ? 200 : 260,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/family.webp',
                fit: BoxFit.cover,
                alignment: Alignment(1, compact ? -.28 : -.55),
                excludeFromSemantics: true,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    stops: [0, .39, .77],
                    colors: [
                      Color(0xff20152d),
                      Color(0xdf21172f),
                      Color(0x00170e20),
                    ],
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(compact ? 17 : 24),
                  child: Text(
                    'Our family\nin pictures',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: compact ? 28 : 40,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.9,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class PhotoCard extends StatefulWidget {
  const PhotoCard({
    super.key,
    required this.photo,
    required this.url,
    required this.family,
  });
  final FamilyPhoto photo;
  final String? url;
  final Family family;

  @override
  State<PhotoCard> createState() => _PhotoCardState();
}

class _PhotoCardState extends State<PhotoCard> {
  bool reacting = false;

  Future<void> react() async {
    setState(() => reacting = true);
    try {
      await widget.family.reactToPhoto(widget.photo);
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => reacting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final address = widget.url;
    final photo = widget.photo;
    final liked = photo.reactions.contains(widget.family.me?.id);
    final date = MaterialLocalizations.of(
      context,
    ).formatShortDate(photo.createdAt.toLocal());
    return Material(
      color: lavenderTint,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: address == null
            ? null
            : () => showDialog<void>(
                context: context,
                builder: (dialogContext) => Dialog(
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 900,
                      maxHeight: 820,
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            child: Center(
                              child: NetworkPhoto(
                                url: address,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: IconButton.filledTonal(
                            tooltip: 'Close photo',
                            onPressed: () => Navigator.pop(dialogContext),
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetworkPhoto(url: address),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton.filledTonal(
                tooltip: 'Photo comments',
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        PhotoCommentsPage(family: widget.family, photo: photo),
                  ),
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Tooltip(
                message: liked ? 'Remove your heart' : 'Send a heart',
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: reacting ? null : react,
                  icon: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 17,
                  ),
                  label: Text('${photo.reactions.length}'),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xe0000000)],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 13, 10, 9),
                  child: Text(
                    '${photo.author} · $date',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class NetworkPhoto extends StatelessWidget {
  const NetworkPhoto({super.key, required this.url, this.fit = BoxFit.cover});

  final String? url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => switch (url) {
    final address? => Image.network(
      address,
      fit: fit,
      errorBuilder: (context, _, _) =>
          const Center(child: Icon(Icons.broken_image_outlined)),
    ),
    null => const Center(child: Icon(Icons.image_outlined, color: muted)),
  };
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
