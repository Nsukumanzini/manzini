// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family.dart';

class InviteDialog extends StatefulWidget {
  const InviteDialog({super.key, required this.family});

  final Family family;

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final name = TextEditingController();
  final email = TextEditingController();
  String? code;
  String? error;
  bool busy = false;
  bool copied = false;

  Future<void> issue() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final invitation = await widget.family.issueInvite(name.text, email.text);
      if (mounted) setState(() => code = invitation);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> copy() async {
    final url = const String.fromEnvironment('FAMILY_WEB_URL');
    final destination = url.isEmpty
        ? 'Open Manzini Family.'
        : 'Open Manzini Family at $url.';
    try {
      await Clipboard.setData(
        ClipboardData(
          text:
              '$destination Choose “I have an invitation”.\n'
              'Email: ${email.text.trim()}\nInvitation code: $code\n'
              'This invitation expires in seven days.',
        ),
      );
      if (mounted) setState(() => copied = true);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Select the code above to copy it manually.');
      }
    }
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final invitation = code;
    return AlertDialog(
      title: Text(
        invitation == null ? 'Invite a family member' : 'Invitation ready',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (invitation == null) ...[
            TextField(
              controller: name,
              enabled: !busy,
              textCapitalization: TextCapitalization.words,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Family member’s name',
                counterText: '',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              onSubmitted: (_) => issue(),
              decoration: const InputDecoration(
                labelText: 'Family member’s email',
              ),
            ),
            const SizedBox(height: 14),
            const Text('A new code replaces any unused code for this email.'),
          ] else ...[
            Text(
              'For ${email.text.trim()}. Share this code privately. It expires after seven days.',
            ),
            const SizedBox(height: 14),
            SelectableText(
              invitation,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
          if (error case final message?) ...[
            const SizedBox(height: 10),
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(invitation == null ? 'Cancel' : 'Done'),
        ),
        if (invitation == null)
          FilledButton(
            onPressed: busy ? null : issue,
            child: Text(busy ? 'Creating…' : 'Create invitation'),
          )
        else
          FilledButton.icon(
            onPressed: copy,
            icon: const Icon(Icons.copy_rounded),
            label: Text(copied ? 'Copied' : 'Copy invitation'),
          ),
      ],
    );
  }
}
