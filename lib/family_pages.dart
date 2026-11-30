// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family.dart';
import 'gallery.dart';
import 'palette.dart';
import 'text_entry.dart';

class PageHeading extends StatelessWidget {
  const PageHeading(this.title, this.description, {super.key});
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
      ),
      Text(description, style: const TextStyle(color: muted)),
    ],
  );
}

void _notice(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key, required this.family, required this.onOpen});
  final Family family;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: ListenableBuilder(
      listenable: family,
      builder: (context, _) => RefreshIndicator(
        onRefresh: family.loadActivity,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (family.activityError && !family.activityReady)
              ListTile(
                title: const Text('Could not load notifications.'),
                trailing: TextButton(
                  onPressed: family.loadActivity,
                  child: const Text('Retry'),
                ),
              )
            else if (!family.activityReady)
              const Center(child: CircularProgressIndicator())
            else if (family.activity.isEmpty)
              const ListTile(
                leading: Icon(Icons.notifications_none),
                title: Text('You’re all caught up'),
              ),
            for (final entry in family.activity.entries)
              _ActivityPreviewTile(
                key: ValueKey((entry.key, entry.value.latest)),
                family: family,
                stream: entry.key,
                latest: entry.value.latest,
                count: entry.value.count,
                fallbackTitle: switch (entry.key) {
                  'gallery' => 'New photos',
                  'comments' => 'New photo comments',
                  'updates' => 'Family updates',
                  'family' => 'Family chat',
                  _ =>
                    family.accounts
                            .where(
                              (member) => entry.key == 'direct:${member.id}',
                            )
                            .firstOrNull
                            ?.name ??
                        'Direct chat',
                },
                onTap: () {
                  Navigator.of(context).pop();
                  onOpen(entry.key);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class _ActivityPreviewTile extends StatefulWidget {
  const _ActivityPreviewTile({
    super.key,
    required this.family,
    required this.stream,
    required this.latest,
    required this.count,
    required this.fallbackTitle,
    required this.onTap,
  });

  final Family family;
  final String stream;
  final int latest;
  final int count;
  final String fallbackTitle;
  final VoidCallback onTap;

  @override
  State<_ActivityPreviewTile> createState() => _ActivityPreviewTileState();
}

class _ActivityPreviewTileState extends State<_ActivityPreviewTile> {
  late final preview = widget.family.activityPreview(
    widget.stream,
    widget.latest,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: preview,
    builder: (context, snapshot) {
      final alert = snapshot.data;
      return ListTile(
        leading: Icon(switch (widget.stream) {
          'gallery' => Icons.photo_outlined,
          'comments' => Icons.mode_comment_outlined,
          'updates' => Icons.campaign_outlined,
          _ => Icons.chat_outlined,
        }),
        title: Text(alert?.title ?? widget.fallbackTitle),
        subtitle: Text(
          alert?.body ?? '${widget.count} unread',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Badge.count(count: widget.count),
        onTap: widget.onTap,
      );
    },
  );
}

Future<void> openMemberProfile(BuildContext context, Family family, int id) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _MemberProfilePage(family: family, id: id),
      ),
    );

class _MemberProfilePage extends StatelessWidget {
  const _MemberProfilePage({required this.family, required this.id});

  final Family family;
  final int id;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Family profile')),
    body: ListenableBuilder(
      listenable: family,
      builder: (context, _) {
        final member = family.accounts
            .where((member) => member.id == id && !member.disabled)
            .firstOrNull;
        if (member == null) {
          return const Center(child: Text('This profile is unavailable.'));
        }
        final path = member.avatarPath;
        final birthday = member.birthday;
        return Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 86,
                    backgroundColor: waterTint,
                    foregroundColor: accent,
                    child: path == null
                        ? const Icon(Icons.person_outline_rounded, size: 64)
                        : ClipOval(
                            child: SizedBox.square(
                              dimension: 172,
                              child: NetworkPhoto(
                                url: family.imageUrl(path),
                                offlineKey: family.offlineImageKey(path),
                              ),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  member.name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 20),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.cake_outlined, color: accent),
                    title: const Text('Birthday'),
                    subtitle: Text(
                      birthday == null
                          ? 'Birthday not shared'
                          : MaterialLocalizations.of(
                              context,
                            ).formatShortMonthDay(birthday),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.family});
  final Family family;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final birthday = widget.family.birthday();
  bool busy = false;

  Future<void> _photo() async {
    setState(() => busy = true);
    try {
      await pickFamilyPhoto(widget.family, avatar: true);
    } on ApiFailure catch (error) {
      if (mounted) _notice(context, error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Profile')),
    body: ListenableBuilder(
      listenable: widget.family,
      builder: (context, _) {
        final member = widget.family.me;
        if (member == null) return const SizedBox.shrink();
        final image = widget.family.imageUrl(member.avatarPath);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: CircleAvatar(
                radius: 56,
                backgroundColor: waterTint,
                foregroundColor: accent,
                child: member.avatarPath == null
                    ? const Icon(Icons.person_outline, size: 42)
                    : ClipOval(
                        child: SizedBox.square(
                          dimension: 112,
                          child: NetworkPhoto(
                            url: image,
                            offlineKey: widget.family.offlineImageKey(
                              member.avatarPath!,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            Center(
              child: TextButton(
                onPressed: busy ? null : _photo,
                child: Text(busy ? 'Uploading…' : 'Change profile photo'),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Nickname'),
              subtitle: Text(member.name),
            ),
            FutureBuilder(
              future: birthday,
              builder: (context, snapshot) => ListTile(
                leading: const Icon(Icons.cake_outlined),
                title: const Text('Date of birth'),
                subtitle: Text(switch (snapshot.data) {
                  final date? => MaterialLocalizations.of(
                    context,
                  ).formatFullDate(date),
                  _ when snapshot.hasError =>
                    'Date of birth is unavailable right now',
                  _ when snapshot.connectionState != ConnectionState.done =>
                    'Loading…',
                  _ => 'No date of birth on file',
                }),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: const Text('Change password'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => _PasswordPage(family: family)),
          ),
        ),
      ],
    ),
  );
}

class _PasswordPage extends StatefulWidget {
  const _PasswordPage({required this.family});
  final Family family;

  @override
  State<_PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<_PasswordPage> {
  final password = TextEditingController();
  bool busy = false;
  String? error;

  Future<void> _save() async {
    if (busy) return;
    dismissAppKeyboard(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.family.changePassword(password.text);
      if (!mounted) return;
      _notice(context, 'Password updated.');
      Navigator.of(context).pop();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Change password')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        AppTextField(
          controller: password,
          obscureText: true,
          readOnly: busy,
          enableSuggestions: false,
          autocorrect: false,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: 'New password',
            errorText: error,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: busy ? null : _save,
          child: Text(busy ? 'Saving…' : 'Update password'),
        ),
      ],
    ),
  );
}

class AccountManagementPage extends StatefulWidget {
  const AccountManagementPage({super.key, required this.family});
  final Family family;

  @override
  State<AccountManagementPage> createState() => _AccountManagementPageState();
}

class _AccountManagementPageState extends State<AccountManagementPage> {
  bool busy = false;

  Future<void> _manage(Member member, {required bool reset}) async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(reset ? 'Reset password?' : 'Disable account?'),
        content: Text(
          reset
              ? '${member.name} will be signed out of their devices. You’ll get a new password to share privately.'
              : '${member.name} will lose access to the family space. You can restore access by resetting their password.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(reset ? 'Reset password' : 'Disable account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      final password = await widget.family.manageAccount(member, reset: reset);
      if (!mounted) return;
      if (password == null) {
        _notice(context, '${member.name}’s account is disabled.');
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('New password for ${member.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Share this privately. After logging in, they can change it in Settings.',
              ),
              const SizedBox(height: 12),
              SelectableText(password),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: password));
                if (dialog.mounted) Navigator.pop(dialog);
              },
              child: const Text('Copy password'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } on ApiFailure catch (error) {
      if (mounted) _notice(context, error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Manage family accounts')),
    body: ListenableBuilder(
      listenable: widget.family,
      builder: (context, _) {
        final accounts = widget.family.accounts.where(
          (member) => !member.canInvite,
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (accounts.isEmpty)
              const ListTile(
                title: Text('Registered family accounts will appear here.'),
              ),
            for (final member in accounts)
              ListTile(
                leading: Icon(
                  member.disabled
                      ? Icons.person_off_outlined
                      : Icons.person_outline,
                ),
                title: Text(member.name),
                subtitle: Text(member.disabled ? 'Disabled' : 'Active'),
                trailing: PopupMenuButton<bool>(
                  tooltip: 'Manage ${member.name}',
                  enabled: !busy,
                  onSelected: (reset) => _manage(member, reset: reset),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: true,
                      child: Text(
                        member.disabled
                            ? 'Restore and reset password'
                            : 'Reset password',
                      ),
                    ),
                    if (!member.disabled)
                      const PopupMenuItem(
                        value: false,
                        child: Text('Disable account'),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.family});
  final Family family;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  final now = DateTime.now();
  late DateTime month = DateTime(now.year, now.month);
  late Future<List<Json>> events = widget.family.events(month);
  late int revision = widget.family.calendarRevision;
  bool busy = false;
  int? day;

  @override
  void didUpdateWidget(covariant CalendarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (revision != widget.family.calendarRevision) {
      revision = widget.family.calendarRevision;
      events = widget.family.events(month);
    }
  }

  void _month(int by) => setState(() {
    month = DateTime(month.year, month.month + by);
    day = null;
    events = widget.family.events(month);
  });

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() => events = widget.family.events(month));
    try {
      await events;
    } catch (_) {
      /* The list shows its own error. */
    }
  }

  Future<void> _create() async {
    if (busy) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: day != null
          ? DateTime(month.year, month.month, day!)
          : month.year == now.year && month.month == now.month
          ? now
          : month,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      helpText: 'Choose an event date',
    );
    if (picked == null || !mounted) return;
    final title = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _EventTitlePage(date: picked)),
    );
    if (!mounted || title == null) return;
    setState(() => busy = true);
    try {
      await widget.family.addEvent(picked, title);
      if (!mounted) return;
      month = DateTime(picked.year, picked.month);
      day = picked.day;
      await _reload();
    } catch (_) {
      if (mounted) _notice(context, 'Could not save the event. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _remove(Json event) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove this event?'),
        content: Text(event['title'] as String),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => busy = true);
    try {
      await widget.family.removeEvent(event['id'] as int);
      await _reload();
    } catch (_) {
      if (mounted) _notice(context, 'Could not remove the event. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final first = DateUtils.firstDayOffset(month.year, month.month, dates);
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: PageHeading(
                      'Family calendar',
                      'Birthdays and family plans.',
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : _create,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add event'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FutureBuilder(
                future: events,
                builder: (context, snapshot) {
                  final rows = snapshot.data ?? const <Json>[];
                  final datesWithEvents = {
                    for (final event in rows)
                      DateTime.parse(event['event_day'] as String).day,
                  };
                  final visible = day == null
                      ? rows
                      : rows
                            .where(
                              (event) =>
                                  DateTime.parse(
                                    event['event_day'] as String,
                                  ).day ==
                                  day,
                            )
                            .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 5, 10, 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: edge),
                          gradient: const LinearGradient(
                            colors: [
                              paper,
                              Color(0xffe4f3fc),
                              Color(0xffe6f8fc),
                            ],
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Previous month',
                                  onPressed:
                                      month.year > 1900 || month.month > 1
                                      ? () => _month(-1)
                                      : null,
                                  icon: const Icon(Icons.chevron_left),
                                ),
                                Expanded(
                                  child: Text(
                                    dates.formatMonthYear(month),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Next month',
                                  onPressed: month.year < 2200
                                      ? () => _month(1)
                                      : null,
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                for (var i = 0; i < 7; i++)
                                  Expanded(
                                    child: Text(
                                      dates.narrowWeekdays[(i +
                                              dates.firstDayOfWeekIndex) %
                                          7],
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: muted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            for (
                              var week = 0;
                              week < (first + days + 6) ~/ 7;
                              week++
                            )
                              Row(
                                children: [
                                  for (var col = 0; col < 7; col++)
                                    Expanded(
                                      child: _dayCell(
                                        week * 7 + col - first + 1,
                                        days,
                                        datesWithEvents,
                                        dates,
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              day == null
                                  ? 'This month'
                                  : dates.formatMediumDate(
                                      DateTime(month.year, month.month, day!),
                                    ),
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (day != null)
                            TextButton(
                              onPressed: () => setState(() => day = null),
                              child: const Text('Show all'),
                            ),
                        ],
                      ),
                      if (snapshot.connectionState != ConnectionState.done)
                        const LinearProgressIndicator()
                      else if (snapshot.hasError)
                        ListTile(
                          title: const Text('Could not load events.'),
                          trailing: TextButton(
                            onPressed: _reload,
                            child: const Text('Retry'),
                          ),
                        )
                      else if (visible.isEmpty)
                        const Card(
                          child: ListTile(
                            leading: Icon(Icons.event_available_outlined),
                            title: Text('No family events planned.'),
                          ),
                        )
                      else
                        for (final event in visible) _eventTile(event, dates),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dayCell(
    int number,
    int count,
    Set<int> populated,
    MaterialLocalizations dates,
  ) {
    if (number < 1 || number > count) return const SizedBox(height: 40);
    final date = DateTime(month.year, month.month, number);
    final active = day == number;
    final today = DateUtils.isSameDay(now, date);
    return SizedBox(
      height: 41,
      child: IconButton(
        tooltip: dates.formatFullDate(date),
        isSelected: active,
        onPressed: () => setState(() => day = number),
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: active
              ? accent
              : today
              ? waterTint
              : null,
        ),
        icon: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$number',
              style: TextStyle(
                color: active ? paper : ink,
                fontWeight: today || active ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 1),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: populated.contains(number)
                    ? active
                          ? paper
                          : accent
                    : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _eventTile(Json event, MaterialLocalizations dates) {
    final birthday = event['birthday'] == true;
    final me = widget.family.me;
    return Card(
      color: paper,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: birthday ? waterTint : aquaTint,
          foregroundColor: accent,
          child: Icon(birthday ? Icons.cake_outlined : Icons.event_outlined),
        ),
        title: Text(
          event['title'] as String,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          dates.formatFullDate(DateTime.parse(event['event_day'] as String)),
        ),
        trailing:
            !birthday && (me?.id == event['member_id'] || me?.canInvite == true)
            ? IconButton(
                tooltip: 'Remove event',
                onPressed: busy ? null : () => _remove(event),
                icon: const Icon(Icons.delete_outline),
              )
            : null,
      ),
    );
  }
}

class _EventTitlePage extends StatefulWidget {
  const _EventTitlePage({required this.date});
  final DateTime date;

  @override
  State<_EventTitlePage> createState() => _EventTitlePageState();
}

class _EventTitlePageState extends State<_EventTitlePage> {
  final title = TextEditingController();

  void _save() {
    final name = title.text.trim();
    if (name.isEmpty) return;
    dismissAppKeyboard(context);
    Navigator.of(context).pop(name);
  }

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add family event')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(MaterialLocalizations.of(context).formatFullDate(widget.date)),
        const SizedBox(height: 14),
        AppTextField(
          controller: title,
          maxLength: 100,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Event name'),
        ),
        ValueListenableBuilder(
          valueListenable: title,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty ? null : _save,
            child: const Text('Save event'),
          ),
        ),
      ],
    ),
  );
}
