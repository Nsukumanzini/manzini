import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'family.dart';
import 'gallery.dart';
import 'palette.dart';
import 'text_entry.dart';

class UpdatesPage extends StatefulWidget {
  const UpdatesPage({super.key, required this.family, required this.open});
  final Family family;
  final ValueChanged<Json> open;
  @override
  State<UpdatesPage> createState() => _UpdatesPageState();
}

class _UpdatesPageState extends State<UpdatesPage> {
  int latest = 0;
  late Future<List<Json>> rows = load();
  Future<List<Json>> load() async {
    final data = await widget.family.recentUpdates();
    if (data.isNotEmpty) {
      latest = data.first['id'] as int;
      unawaited(widget.family.markRead('updates', latest));
    }
    return data;
  }

  void changed() {
    final newId = widget.family.activity['updates']?.latest ?? 0;
    if (newId > latest) {
      latest = newId;
      setState(() => rows = load());
    }
  }

  @override
  void initState() {
    super.initState();
    widget.family.addListener(changed);
  }

  @override
  void dispose() {
    widget.family.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Family updates')),
    body: FutureBuilder(
      future: rows,
      builder: (context, state) {
        if (state.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => rows = load()),
              child: const Text('Could not load updates. Retry'),
            ),
          );
        }
        if (!state.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (state.data!.isEmpty)
              const ListTile(title: Text('You’re all caught up.')),
            for (final item in state.data!)
              Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: lavenderTint,
                    foregroundColor: accent,
                    child: Icon(switch (item['kind']) {
                      'notice' => Icons.campaign_outlined,
                      'event' => Icons.event_outlined,
                      'report' => Icons.flag_outlined,
                      _ => Icons.favorite_border,
                    }),
                  ),
                  title: Text(item['label'] as String),
                  subtitle: Text(
                    MaterialLocalizations.of(context).formatShortDate(
                      DateTime.parse(item['created_at'] as String).toLocal(),
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => widget.open(item),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class NoticeCenter extends StatefulWidget {
  const NoticeCenter({super.key, required this.family});
  final Family family;
  @override
  State<NoticeCenter> createState() => _NoticeCenterState();
}

class _NoticeCenterState extends State<NoticeCenter> {
  final title = TextEditingController();
  final body = TextEditingController();
  bool persistent = false;
  int target = 0;
  bool sending = false;

  Future<void> publish() async {
    final heading = title.text.trim();
    final message = body.text.trim();
    if (sending || heading.isEmpty || message.isEmpty) {
      if (!sending) feedback('Enter a title and message.');
      return;
    }
    dismissAppKeyboard(context);
    setState(() => sending = true);
    try {
      await widget.family.sendNotice(
        heading,
        message,
        target: target == 0 ? null : target,
        persistent: persistent,
      );
      title.clear();
      body.clear();
      if (mounted) feedback('Notice published.');
    } catch (_) {
      if (mounted) feedback('Could not publish the notice.');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void feedback(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> withdraw(FamilyNotice notice) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Withdraw this notice?'),
        content: Text(notice.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.family.withdrawNotice(notice.id);
    } catch (_) {
      if (mounted) feedback('Could not withdraw the notice.');
    }
  }

  @override
  void dispose() {
    title.dispose();
    body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Organizer notices')),
    body: ListenableBuilder(
      listenable: widget.family,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppTextField(
            controller: title,
            readOnly: sending,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Notice title'),
          ),
          const SizedBox(height: 8),
          AppTextField(
            controller: body,
            readOnly: sending,
            maxLength: 1600,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'Message'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            key: ValueKey(target),
            initialValue:
                widget.family.accounts.any((person) => person.id == target)
                ? target
                : 0,
            decoration: const InputDecoration(labelText: 'Send to'),
            items: [
              const DropdownMenuItem(value: 0, child: Text('Everyone')),
              for (final person in widget.family.accounts.where(
                (person) => person.id != widget.family.me?.id,
              ))
                DropdownMenuItem(
                  value: person.id,
                  child: Text(person.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: sending
                ? null
                : (value) => setState(() => target = value ?? 0),
          ),
          SwitchListTile(
            title: const Text('Show on every app opening'),
            subtitle: Text(
              persistent
                  ? 'The notice stays active until withdrawn.'
                  : 'Each person sees this popup once.',
            ),
            value: persistent,
            onChanged: sending
                ? null
                : (value) => setState(() => persistent = value),
          ),
          FilledButton.icon(
            onPressed: sending ? null : publish,
            icon: const Icon(Icons.campaign_outlined),
            label: Text(sending ? 'Publishing…' : 'Publish notice'),
          ),
          const SizedBox(height: 20),
          const Text(
            'Active notices',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          for (final notice in widget.family.notices)
            Card(
              child: ListTile(
                title: Text(notice.title),
                subtitle: Text(
                  notice.body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Withdraw notice',
                  onPressed: () => withdraw(notice),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ReportCenter extends StatefulWidget {
  const ReportCenter({super.key, required this.family});
  final Family family;
  @override
  State<ReportCenter> createState() => _ReportCenterState();
}

class _ReportCenterState extends State<ReportCenter> {
  late Future<List<Json>> reports = widget.family.postReports();
  int last = -1;
  void changed() {
    if (last == widget.family.reportsRevision) return;
    last = widget.family.reportsRevision;
    setState(() => reports = widget.family.postReports());
  }

  @override
  void initState() {
    super.initState();
    last = widget.family.reportsRevision;
    widget.family.addListener(changed);
  }

  @override
  void dispose() {
    widget.family.removeListener(changed);
    super.dispose();
  }

  Future<void> open(int id) async {
    try {
      final photo = await widget.family.photoById(id);
      if (mounted && photo != null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) =>
                PhotoCommentsPage(family: widget.family, photo: photo),
          ),
        );
      }
    } catch (_) {
      if (mounted) notice('Could not open that post.');
    }
  }

  Future<void> resolve(int id) async {
    try {
      await widget.family.resolveReport(id);
      if (mounted) setState(() => reports = widget.family.postReports());
    } catch (_) {
      if (mounted) notice('Could not resolve the report.');
    }
  }

  void notice(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reported posts')),
    body: FutureBuilder(
      future: reports,
      builder: (context, state) {
        if (state.hasError) {
          return Center(
            child: TextButton(
              onPressed: () =>
                  setState(() => reports = widget.family.postReports()),
              child: const Text('Retry loading reports'),
            ),
          );
        }
        if (!state.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (state.data!.isEmpty)
              const ListTile(title: Text('No reports to review.')),
            for (final row in state.data!)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(row['reason'] as String),
                  subtitle: Text(
                    (row['family_members'] as Json?)?['name'] as String? ??
                        'Family member',
                  ),
                  onTap: () => open(row['photo_id'] as int),
                  trailing: IconButton(
                    tooltip: 'Resolve report',
                    onPressed: () => resolve(row['id'] as int),
                    icon: const Icon(Icons.check_rounded),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
