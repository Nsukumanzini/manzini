// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'family.dart';
import 'family_pages.dart';
import 'gallery.dart';
import 'palette.dart';
import 'social_pages.dart';

class OrganizerDashboard extends StatelessWidget {
  const OrganizerDashboard({super.key, required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Organizer dashboard')),
    body: ListenableBuilder(
      listenable: family,
      builder: (context, _) {
        if (family.me?.canInvite != true) {
          return const Center(child: Text('Organizer access is required.'));
        }
        final pages = [
          (
            title: 'Family accounts',
            detail: 'Disable accounts or help members regain access.',
            icon: Icons.manage_accounts_outlined,
            open: () => AccountManagementPage(family: family),
          ),
          (
            title: 'Family notices',
            detail: 'Send and manage pop-up messages for the family.',
            icon: Icons.campaign_outlined,
            open: () => NoticeCenter(family: family),
          ),
          (
            title: 'Reported posts',
            detail: 'Review posts flagged by family members.',
            icon: Icons.flag_outlined,
            open: () => ReportCenter(family: family),
          ),
          (
            title: 'Lizzy’s memorial',
            detail: 'Add or remove photos in the Gallery slideshow.',
            icon: Icons.local_florist_outlined,
            open: () => _ManageMemorial(family: family),
          ),
        ];
        return _OrganizerContent(
          children: [
            for (final page in pages)
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                  leading: Icon(page.icon, color: accent),
                  title: Text(page.title),
                  subtitle: Text(page.detail),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(
                    context,
                  ).push<void>(MaterialPageRoute(builder: (_) => page.open())),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _OrganizerContent extends StatelessWidget {
  const _OrganizerContent({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 680),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: children,
      ),
    ),
  );
}

class _ManageMemorial extends StatefulWidget {
  const _ManageMemorial({required this.family});
  final Family family;

  @override
  State<_ManageMemorial> createState() => _ManageMemorialState();
}

class _ManageMemorialState extends State<_ManageMemorial> {
  bool uploading = false;
  String? removing;
  Family get family => widget.family;

  void showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> addPhotos() async {
    setState(() => uploading = true);
    try {
      final photos = await pickGalleryPhotos();
      if (!mounted || photos.isEmpty) return;
      await family.uploadMemorialPhotos(photos);
      showMessage(
        photos.length == 1
            ? 'Photo added to Lizzy’s memorial.'
            : '${photos.length} photos added to Lizzy’s memorial.',
      );
    } on ApiFailure catch (error) {
      showMessage(error.message);
    } catch (_) {
      showMessage('Could not open the selected photos.');
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  Future<void> removePhoto(String path) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove memorial photo?'),
        content: const Text(
          'This photo will be removed from Lizzy’s slideshow.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove photo'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => removing = path);
    try {
      await family.deleteMemorialPhoto(path);
      showMessage('Photo removed from Lizzy’s memorial.');
    } on ApiFailure catch (error) {
      showMessage(error.message);
    } finally {
      if (mounted) setState(() => removing = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lizzy’s memorial')),
    body: ListenableBuilder(
      listenable: family,
      builder: (context, _) {
        if (family.me?.canInvite != true) {
          return const Center(child: Text('Organizer access is required.'));
        }
        final paths = family.memorialPaths;
        final busy = uploading || removing != null;
        return _OrganizerContent(
          children: [
            Text(
              'In loving memory',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text('Choose up to 10 photos of Lizzy at a time.'),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: busy ? null : addPhotos,
                icon: uploading
                    ? const SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(uploading ? 'Adding photos…' : 'Add photos'),
              ),
            ),
            const SizedBox(height: 14),
            if (family.memorialError case final message?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(message),
                trailing: TextButton(
                  onPressed: family.loadMemorial,
                  child: const Text('Retry'),
                ),
              )
            else if (paths.isEmpty)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: Text(
                    family.memorialLoading
                        ? 'Loading photos…'
                        : 'Add the first photo of Lizzy.',
                  ),
                ),
              ),
            for (final (index, path) in paths.indexed)
              Card(
                key: ValueKey(path),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 44,
                      child: NetworkPhoto(url: family.imageUrl(path)),
                    ),
                  ),
                  title: Text('Photo ${index + 1}'),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => GalleryPhotoViewer(
                        family: family,
                        paths: paths,
                        initialPath: path,
                        memorial: true,
                      ),
                    ),
                  ),
                  trailing: removing == path
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : IconButton(
                          tooltip: 'Remove photo ${index + 1}',
                          onPressed: busy ? null : () => removePhoto(path),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
