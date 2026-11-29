import 'dart:convert';

// Keep the shared SDK Material dependency used by the rest of the app.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family.dart';
import 'gallery.dart';
import 'palette.dart';
import 'registration_link.dart';
import 'text_entry.dart';

class Entry extends StatefulWidget {
  const Entry({super.key, required this.family});

  final Family family;

  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  final name = TextEditingController();
  final password = TextEditingController();
  final invite = currentRegistrationInvite();
  DateTime? birthday;
  Uint8List? avatar;
  bool pickingPhoto = false;
  bool busy = false;
  bool reveal = false;
  late bool registering = invite != null;
  String? error;

  Future<void> chooseBirthday() async {
    dismissAppKeyboard(context);
    final now = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: birthday ?? DateTime(now.year - 25),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Choose your date of birth',
    );
    if (mounted && selected != null) setState(() => birthday = selected);
  }

  Future<void> choosePhoto() async {
    if (pickingPhoto) return;
    dismissAppKeyboard(context);
    setState(() {
      pickingPhoto = true;
      error = null;
    });
    try {
      final bytes = await selectFamilyPhoto(avatar: true);
      if (mounted && bytes != null) setState(() => avatar = bytes);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => pickingPhoto = false);
    }
  }

  Future<void> submit() async {
    if (busy || pickingPhoto || (registering && invite == null)) return;
    final nickname = name.text.trim();
    final pass = password.text;
    if (nickname.isEmpty || pass.isEmpty) {
      setState(() => error = 'Enter your nickname and password.');
      return;
    }
    if (registering && birthday == null) {
      setState(() => error = 'Choose your date of birth.');
      return;
    }
    if (registering && (pass.length < 8 || utf8.encode(pass).length > 72)) {
      setState(
        () => error =
            'Choose a password of at least 8 characters and no more than 72 bytes.',
      );
      return;
    }
    dismissAppKeyboard(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.family.authenticate(
        nickname,
        pass,
        signUp: registering,
        invitation: registering ? invite : null,
        birthday: registering ? birthday : null,
        avatar: registering ? avatar : null,
      );
      if (registering) clearRegistrationInvite();
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void switchScreen(bool register) {
    if (busy || pickingPhoto || registering == register) return;
    dismissAppKeyboard(context);
    setState(() {
      registering = register;
      reveal = false;
      error = null;
      password.clear();
    });
  }

  void showPasswordHelp() {
    dismissAppKeyboard(context);
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Forgot password?'),
        content: const Text(
          'Ask your family organizer to reset it and share a new password with you privately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    name.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850 && !keyboardOpen;
        final compact = keyboardOpen || constraints.maxHeight < 550;
        final form = _form(context, wide: wide, compact: compact);
        return Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 32 : 16,
              vertical: compact ? 8 : 24,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 980 : 500),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xfffdfbff),
                  border: Border.all(color: edge),
                  borderRadius: BorderRadius.circular(wide ? 30 : 26),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x153e2a60),
                      blurRadius: 38,
                      offset: Offset(0, 15),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(wide ? 29 : 25),
                  child: wide
                      ? IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Expanded(flex: 9, child: _EntryArtwork()),
                              Expanded(flex: 10, child: form),
                            ],
                          ),
                        )
                      : form,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _form(
    BuildContext context, {
    required bool wide,
    required bool compact,
  }) {
    final needsLink = registering && invite == null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? 46 : 22,
        compact
            ? 17
            : wide
            ? 42
            : 24,
        wide ? 46 : 22,
        compact
            ? 17
            : wide
            ? 38
            : 23,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!wide) ...[
            Row(
              children: [
                const Expanded(child: _EntryBrand()),
                if (!compact)
                  Image.asset(
                    'assets/splash-family.webp',
                    width: 68,
                    height: 56,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
              ],
            ),
            SizedBox(height: compact ? 12 : 15),
          ],
          Semantics(
            header: true,
            child: Text(
              registering ? 'Create your account' : 'Welcome back',
              style: TextStyle(
                color: ink,
                fontSize: wide ? 38 : 32,
                height: 1.08,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.25,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            registering
                ? 'Set up your profile to join the family space.'
                : 'Log in to Manzini Family.',
            style: const TextStyle(color: muted, fontSize: 15, height: 1.4),
          ),
          SizedBox(height: compact ? 14 : 22),
          _EntryTabs(
            registering: registering,
            onChange: busy || pickingPhoto ? null : switchScreen,
          ),
          if (!widget.family.configured) ...[
            const SizedBox(height: 18),
            const Text(
              'Manzini Family is temporarily unavailable.',
              style: TextStyle(color: muted),
            ),
          ] else if (needsLink) ...[
            const SizedBox(height: 22),
            const _RegistrationHelp(),
          ] else ...[
            SizedBox(height: compact ? 16 : 22),
            if (registering) ...[
              _ProfilePhoto(
                avatar: avatar,
                picking: pickingPhoto,
                onPick: busy || pickingPhoto ? null : choosePhoto,
                onRemove: busy || avatar == null
                    ? null
                    : () => setState(() => avatar = null),
              ),
              const SizedBox(height: 16),
            ],
            AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    controller: name,
                    readOnly: busy,
                    maxLength: registering ? 60 : null,
                    autofillHints: const [AutofillHints.username],
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    decoration: _decoration(
                      registering ? 'Nickname' : 'Name or nickname',
                      Icons.person_outline_rounded,
                    ),
                  ),
                  if (registering)
                    const Padding(
                      padding: EdgeInsets.only(left: 4, top: 5),
                      child: Text(
                        'For example, Malum Ntsako or mama lunghi',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (registering) ...[
                    _BirthdayField(
                      birthday: birthday,
                      onTap: busy ? null : chooseBirthday,
                    ),
                    const SizedBox(height: 12),
                  ],
                  AppTextField(
                    controller: password,
                    readOnly: busy,
                    obscureText: !reveal,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: [
                      registering
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => submit(),
                    decoration:
                        _decoration(
                          'Password',
                          Icons.lock_outline_rounded,
                        ).copyWith(
                          suffixIcon: IconButton(
                            tooltip: reveal ? 'Hide password' : 'Show password',
                            onPressed: () => setState(() => reveal = !reveal),
                            icon: Icon(
                              reveal
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 21,
                            ),
                          ),
                        ),
                  ),
                  if (registering)
                    const Padding(
                      padding: EdgeInsets.only(left: 4, top: 5),
                      child: Text(
                        'Use at least 8 characters',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
            if (!registering)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: busy ? null : showPasswordHelp,
                  child: const Text('Forgot password?'),
                ),
              ),
            if ((error ?? widget.family.syncError) case final message?) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            SizedBox(height: registering ? 18 : 7),
            FilledButton(
              onPressed: busy || pickingPhoto ? null : submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: busy
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(registering ? 'Register' : 'Log in'),
            ),
          ],
        ],
      ),
    );
  }
}

InputDecoration _decoration(String label, IconData icon) => InputDecoration(
  labelText: label,
  counterText: '',
  fillColor: const Color(0xfff7f4fb),
  contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 15),
  prefixIcon: Icon(icon, size: 20, color: muted),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: edge),
  ),
);

class _EntryTabs extends StatelessWidget {
  const _EntryTabs({required this.registering, required this.onChange});

  final bool registering;
  final ValueChanged<bool>? onChange;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xfff0eaf7),
      border: Border.all(color: const Color(0xffece4f4)),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          for (final register in [false, true])
            Expanded(
              child: Semantics(
                selected: registering == register,
                child: TextButton(
                  onPressed: onChange == null
                      ? null
                      : () => onChange!(register),
                  style: TextButton.styleFrom(
                    backgroundColor: registering == register
                        ? paper
                        : Colors.transparent,
                    foregroundColor: registering == register ? accent : muted,
                    minimumSize: const Size(0, 38),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  child: Text(register ? 'Register' : 'Log in'),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _EntryBrand extends StatelessWidget {
  const _EntryBrand({this.onDark = false});
  final bool onDark;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: onDark ? const Color(0x25ffffff) : lavenderTint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SizedBox.square(
          dimension: 39,
          child: Icon(
            Icons.groups_rounded,
            size: 23,
            color: onDark ? paper : accent,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Text(
        'Manzini Family',
        style: TextStyle(
          color: onDark ? paper : ink,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _EntryArtwork extends StatelessWidget {
  const _EntryArtwork();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(.2, .15),
        radius: .85,
        colors: [Color(0xff735097), Color(0xff342044), Color(0xff2c1b3c)],
        stops: [0, .74, 1],
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        const Positioned(
          top: 32,
          left: 33,
          right: 22,
          child: _EntryBrand(onDark: true),
        ),
        Positioned.fill(
          top: 82,
          bottom: 38,
          left: 22,
          right: 22,
          child: Image.asset(
            'assets/splash-family.webp',
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
      ],
    ),
  );
}

class _RegistrationHelp extends StatelessWidget {
  const _RegistrationHelp();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: lavenderTint,
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Padding(
      padding: EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.link_rounded, color: accent),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Open your registration link',
                  style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 4),
                Text(
                  'Ask your family organizer to send you a private link. Open it to finish setting up your account.',
                  style: TextStyle(color: muted, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProfilePhoto extends StatelessWidget {
  const _ProfilePhoto({
    required this.avatar,
    required this.picking,
    required this.onPick,
    required this.onRemove,
  });

  final Uint8List? avatar;
  final bool picking;
  final VoidCallback? onPick;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xfff7f4fb),
    borderRadius: BorderRadius.circular(13),
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      leading: CircleAvatar(
        backgroundColor: lavenderTint,
        foregroundColor: accent,
        backgroundImage: avatar == null ? null : MemoryImage(avatar!),
        child: avatar == null
            ? const Icon(Icons.add_a_photo_outlined, size: 20)
            : null,
      ),
      title: const Text(
        'Profile photo',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        picking
            ? 'Opening photos…'
            : avatar == null
            ? 'Optional'
            : 'Tap to change',
      ),
      trailing: onRemove != null
          ? IconButton(
              tooltip: 'Remove photo',
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: onPick,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
  );
}

class _BirthdayField extends StatelessWidget {
  const _BirthdayField({required this.birthday, required this.onTap});
  final DateTime? birthday;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      alignment: Alignment.centerLeft,
      foregroundColor: birthday == null ? muted : ink,
      backgroundColor: const Color(0xfff7f4fb),
      side: const BorderSide(color: edge),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    child: Row(
      children: [
        const Icon(Icons.calendar_today_outlined, size: 19, color: muted),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            birthday == null
                ? 'Date of birth'
                : 'Date of birth · ${MaterialLocalizations.of(context).formatShortDate(birthday!)}',
          ),
        ),
        const Icon(Icons.expand_more_rounded, size: 19, color: muted),
      ],
    ),
  );
}
