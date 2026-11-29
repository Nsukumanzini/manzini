// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'android_device_push.dart';
import 'browser_push.dart';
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
              ListTile(
                leading: Icon(
                  entry.key == 'gallery' || entry.key == 'comments'
                      ? Icons.photo_outlined
                      : Icons.chat_outlined,
                ),
                title: Text(switch (entry.key) {
                  'gallery' => 'New photos',
                  'comments' => 'New photo comments',
                  'family' => 'Family chat',
                  _ =>
                    family.accounts
                            .where(
                              (member) => entry.key == 'direct:${member.id}',
                            )
                            .firstOrNull
                            ?.name ??
                        'Direct chat',
                }),
                subtitle: Text('${entry.value.count} unread'),
                trailing: const Icon(Icons.chevron_right),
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
                backgroundColor: lavenderTint,
                foregroundColor: accent,
                backgroundImage: image == null ? null : NetworkImage(image),
                child: image == null
                    ? const Icon(Icons.person_outline, size: 42)
                    : null,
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

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.family});
  final Family family;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool saving = false;
  bool pushBusy = false;
  late final Future<bool> androidAvailable = androidDevicePushSupported();
  late Future<bool> pushEnabled = widget.family.devicePushEnabled();

  Future<void> _deviceAlerts(bool enabled) async {
    if (pushBusy) return;
    setState(() => pushBusy = true);
    try {
      if (enabled) {
        await widget.family.enableDevicePush();
      } else {
        await widget.family.disableDevicePush();
      }
      if (mounted) {
        setState(() => pushEnabled = widget.family.devicePushEnabled());
      }
    } catch (error) {
      if (mounted) {
        _notice(
          context,
          error is ApiFailure
              ? error.message
              : 'Could not update device notifications. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => pushBusy = false);
    }
  }

  Future<void> _alerts(bool enabled) async {
    setState(() => saving = true);
    try {
      await widget.family.setAlerts(enabled);
    } on ApiFailure catch (error) {
      if (mounted) _notice(context, error.message);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget deviceSwitch() => FutureBuilder(
    future: pushEnabled,
    builder: (context, state) => SwitchListTile(
      secondary: const Icon(Icons.notifications_active_outlined),
      title: const Text('Device notifications'),
      subtitle: const Text(
        'Receive messages, gallery activity, and the daily calendar at 8:00 AM South Africa time.',
      ),
      value: state.data ?? false,
      onChanged:
          pushBusy ||
              state.connectionState != ConnectionState.done ||
              widget.family.me == null
          ? null
          : _deviceAlerts,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListenableBuilder(
      listenable: widget.family,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('In-app notifications'),
            subtitle: const Text(
              'Show alerts for new messages, photos, and comments while the app is open.',
            ),
            value: widget.family.showAlerts,
            onChanged: saving || widget.family.me == null ? null : _alerts,
          ),
          if (browserPushSupported) deviceSwitch(),
          if (isAndroidApp)
            FutureBuilder(
              future: androidAvailable,
              builder: (context, state) => state.data == true
                  ? deviceSwitch()
                  : const ListTile(
                      leading: Icon(Icons.notifications_active_outlined),
                      title: Text('Device notifications'),
                      subtitle: Text(
                        'This Android installation needs Firebase setup. The web app supports device alerts.',
                      ),
                    ),
            ),
          if (kIsWeb && !browserPushSupported)
            const ListTile(
              leading: Icon(Icons.notifications_active_outlined),
              title: Text('Device notifications'),
              subtitle: Text(
                'On iPhone, add Manzini Family to your Home Screen and open it from there.',
              ),
            ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Change password'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => _PasswordPage(family: widget.family),
              ),
            ),
          ),
        ],
      ),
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
      initialDate: month.year == now.year && month.month == now.month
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
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const PageHeading(
            'Family calendar',
            'Plan gatherings and keep important dates together.',
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: busy ? null : _create,
              icon: const Icon(Icons.add),
              label: const Text('Add event'),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: month.isAfter(DateTime(1900))
                      ? () => _month(-1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    dates.formatMonthYear(month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: month.isBefore(DateTime(2200))
                      ? () => _month(1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          FutureBuilder(
            future: events,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return ListTile(
                  title: const Text('Could not load events.'),
                  trailing: TextButton(
                    onPressed: _reload,
                    child: const Text('Retry'),
                  ),
                );
              }
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty) {
                return const ListTile(
                  title: Text('No family events this month.'),
                );
              }
              final me = widget.family.me;
              return Column(
                children: [
                  for (final event in rows)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.event_outlined),
                        title: Text(event['title'] as String),
                        subtitle: Text(
                          dates.formatFullDate(
                            DateTime.parse(event['event_day'] as String),
                          ),
                        ),
                        trailing:
                            me?.id == event['member_id'] ||
                                me?.canInvite == true
                            ? IconButton(
                                tooltip: 'Remove event',
                                onPressed: busy ? null : () => _remove(event),
                                icon: const Icon(Icons.delete_outline),
                              )
                            : null,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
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
