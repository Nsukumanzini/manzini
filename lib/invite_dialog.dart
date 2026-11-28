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
      final password = await widget.family.issueInvite(name.text);
      if (mounted) setState(() => code = password);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> copy() async {
    const url = String.fromEnvironment('FAMILY_WEB_URL');
    final destination = url.isEmpty
        ? 'Open Manzini Family.'
        : 'Open Manzini Family at $url.';
    try {
      await Clipboard.setData(
        ClipboardData(
          text:
              '$destination Choose Sign up.\nName: ${name.text.trim()}\nPassword: $code',
        ),
      );
      if (mounted) setState(() => copied = true);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Select the password above to copy it manually.',
        );
      }
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final password = code;
    return AlertDialog(
      title: Text(
        password == null ? 'Add a family member' : 'Signup details ready',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (password == null) ...[
            TextField(
              controller: name,
              readOnly: busy,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => issue(),
              decoration: const InputDecoration(
                labelText: 'Family member’s name',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Use a unique name. A new password replaces any unused one for this name.',
            ),
          ] else ...[
            Text(
              'Share this password privately with ${name.text.trim()}. They have seven days to sign up.',
            ),
            const SizedBox(height: 12),
            SelectableText(
              password,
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
          child: Text(password == null ? 'Cancel' : 'Done'),
        ),
        if (password == null)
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
