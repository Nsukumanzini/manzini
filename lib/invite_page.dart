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
  String? link;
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
      const baseUrl = String.fromEnvironment(
        'FAMILY_WEB_URL',
        defaultValue: 'https://manzini-family.vercel.app/',
      );
      final invite = await widget.family.issueInvite(name.text);
      final registrationUrl = Uri.parse(
        baseUrl.isEmpty ? 'https://manzini-family.vercel.app/' : baseUrl,
      ).replace(fragment: 'join=$invite');
      if (mounted) setState(() => link = registrationUrl.toString());
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> copy() async {
    final registrationUrl = link;
    if (registrationUrl == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: registrationUrl));
      if (mounted) setState(() => copied = true);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Select the link above to copy it manually.');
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
    final registrationUrl = link;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          registrationUrl == null
              ? 'Add a family member'
              : 'Registration link ready',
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
                  if (registrationUrl == null) ...[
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
                      'Enter who you’re inviting. A new link replaces any unused link for this name.',
                      style: TextStyle(color: muted),
                    ),
                  ] else ...[
                    Text(
                      'Share this registration link privately with ${name.text.trim()}. It can be used once and expires in seven days.',
                    ),
                    const SizedBox(height: 12),
                    SelectableText(
                      registrationUrl,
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
                        child: Text(
                          registrationUrl == null ? 'Cancel' : 'Done',
                        ),
                      ),
                      if (registrationUrl == null)
                        FilledButton(
                          onPressed: busy ? null : issue,
                          child: Text(busy ? 'Creating…' : 'Create link'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: copy,
                          icon: const Icon(Icons.copy_rounded),
                          label: Text(copied ? 'Copied' : 'Copy link'),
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
