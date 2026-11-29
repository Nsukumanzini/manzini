// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family.dart';
import 'palette.dart';
import 'text_entry.dart';

class InvitePage extends StatefulWidget {
  const InvitePage({super.key, required this.family});
  final Family family;

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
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
              '$destination Choose Register and set your nickname and password.\nInvitation code: $code',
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final password = code;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          password == null ? 'Add a family member' : 'Invitation ready',
        ),
        backgroundColor: paper,
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (password == null) ...[
                    AppTextField(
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
                      'Enter who you’re inviting. A new code replaces any unused invitation for this name.',
                      style: TextStyle(color: muted),
                    ),
                  ] else ...[
                    Text(
                      'Share this invitation code privately with ${name.text.trim()}. They have seven days to register.',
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
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
