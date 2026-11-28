import 'dart:async';
import 'dart:ui';

// The SDK Material library keeps this app compatible across Flutter 3.x.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'family.dart';
import 'invite_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ManziniApp());
}

const ink = Color(0xff100e1a);
const lavender = Color(0xffc9b4ff);
const muted = Color(0xffb8afc8);
const mint = Color(0xffa9ead4);
const edge = Color(0xff383049);
const heroAsset = 'assets/family.webp';

class ManziniApp extends StatefulWidget {
  const ManziniApp({super.key});

  @override
  State<ManziniApp> createState() => _ManziniAppState();
}

class _ManziniAppState extends State<ManziniApp> {
  final family = Family();
  bool showSplash = true;

  @override
  void initState() {
    super.initState();
    unawaited(family.initialize());
    Future<void>.delayed(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => showSplash = false);
    });
  }

  @override
  void dispose() {
    family.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Manzini Family',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: ink,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: lavender,
              brightness: Brightness.dark,
            ).copyWith(
              primary: lavender,
              onPrimary: const Color(0xff211635),
              surface: ink,
            ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xff201a2d),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: ListenableBuilder(
        listenable: family,
        builder: (context, _) {
          final duration = motion(context, 280);
          return AnimatedSwitcher(
            duration: duration,
            child: showSplash || !family.ready
                ? const Stage(key: ValueKey('splash'), child: Splash())
                : family.me == null
                ? Stage(
                    key: const ValueKey('entry'),
                    child: Entry(family: family),
                  )
                : Stage(
                    key: const ValueKey('space'),
                    child: FamilySpace(family: family),
                  ),
          );
        },
      ),
    );
  }
}

Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

class Stage extends StatelessWidget {
  const Stage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0.65, -0.85),
          radius: 1.3,
          colors: [Color(0xff261939), ink, Color(0xff0d111a)],
        ),
      ),
      child: SafeArea(child: SizedBox.expand(child: child)),
    ),
  );
}

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(25);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: edge),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x393e3157), Color(0x211f2640), Color(0x332c2541)],
            ),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.large = false});
  final bool large;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: large ? 78 : 42,
        height: large ? 78 : 42,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(large ? 25 : 14),
          gradient: const LinearGradient(
            colors: [Color(0xffe4d5ff), Color(0xff9e79ee)],
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x409c72fe), blurRadius: 19),
          ],
        ),
        child: Icon(
          Icons.diversity_3_rounded,
          color: const Color(0xff25183c),
          size: large ? 40 : 23,
        ),
      ),
      if (!large) ...[
        const SizedBox(width: 12),
        const Text(
          'Manzini Family',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ],
    ],
  );
}

class Splash extends StatelessWidget {
  const Splash({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1),
      curve: Curves.easeOutBack,
      duration: motion(context, 760),
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Brand(large: true),
          SizedBox(height: 23),
          Text(
            'Manzini Family',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 7),
          Text('Always close.', style: TextStyle(color: muted, fontSize: 16)),
        ],
      ),
    ),
  );
}

class Entry extends StatefulWidget {
  const Entry({super.key, required this.family});
  final Family family;

  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  final email = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  bool joining = false;
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.family.signIn(
        email.text,
        password.text,
        code: joining ? code.text : null,
      );
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save your sign-in. Try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Glass(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Brand(),
              const SizedBox(height: 22),
              ClipRRect(
                borderRadius: BorderRadius.circular(17),
                child: AspectRatio(
                  aspectRatio: 2,
                  child: Image.asset(
                    heroAsset,
                    fit: BoxFit.cover,
                    alignment: Alignment.centerRight,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                joining ? 'Join the family' : 'Welcome to the family',
                style: const TextStyle(
                  fontSize: 29,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                widget.family.configured
                    ? 'Your private space to stay close.'
                    : 'Explore the family space with sample messages and members.',
                style: const TextStyle(color: muted),
              ),
              if (widget.family.configured) ...[
                const SizedBox(height: 20),
                AutofillGroup(
                  child: Column(
                    children: [
                      TextField(
                        controller: email,
                        enabled: !busy,
                        autofillHints: const [AutofillHints.email],
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: password,
                        enabled: !busy,
                        obscureText: true,
                        autofillHints: [
                          joining
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        onSubmitted: joining ? null : (_) => submit(),
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                      ),
                      if (joining) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: code,
                          enabled: !busy,
                          autocorrect: false,
                          onSubmitted: (_) => submit(),
                          decoration: const InputDecoration(
                            labelText: 'Invitation code',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if ((error ?? widget.family.syncError) case final message?) ...[
                  const SizedBox(height: 12),
                  Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 15),
                FilledButton(
                  onPressed: busy ? null : submit,
                  child: Text(
                    busy
                        ? 'Please wait…'
                        : joining
                        ? 'Join family'
                        : 'Sign in',
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          joining = !joining;
                          error = null;
                        }),
                  child: Text(
                    joining
                        ? 'I already have an account'
                        : 'I have an invitation',
                  ),
                ),
              ] else ...[
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: widget.family.enterDemo,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text('Explore demo'),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

enum Destination {
  home('Home', Icons.home_outlined, Icons.home_rounded),
  chat('Chat', Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded),
  family('Family', Icons.people_outline_rounded, Icons.people_rounded);

  const Destination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class FamilySpace extends StatefulWidget {
  const FamilySpace({super.key, required this.family});
  final Family family;

  @override
  State<FamilySpace> createState() => _FamilySpaceState();
}

class _FamilySpaceState extends State<FamilySpace> {
  Destination selected = Destination.home;
  final draft = TextEditingController();
  bool sending = false;
  bool signingOut = false;

  void go(Destination destination) => setState(() => selected = destination);

  Future<void> send() async {
    final original = draft.text;
    final body = original.trim();
    if (sending || body.isEmpty) return;
    setState(() => sending = true);
    try {
      await widget.family.send(body);
      if (mounted && draft.text == original) draft.clear();
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> signOut() async {
    if (signingOut) return;
    setState(() => signingOut = true);
    try {
      await widget.family.signOut();
    } on ApiFailure catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => signingOut = false);
    }
  }

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    final me = family.me;
    if (me == null) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1296),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? 32 : 16,
                wide ? 28 : 12,
                wide ? 32 : 16,
                10,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Brand(),
                          ),
                        ),
                      ),
                      if (family.demo)
                        const Padding(
                          padding: EdgeInsets.only(right: 10),
                          child: Text(
                            'Demo',
                            style: TextStyle(
                              color: mint,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      PopupMenuButton<String>(
                        enabled: !signingOut,
                        tooltip: 'Account',
                        onSelected: (_) => unawaited(signOut()),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'exit',
                            child: Text(family.demo ? 'Exit demo' : 'Sign out'),
                          ),
                        ],
                        child: Avatar(member: me, size: 42),
                      ),
                    ],
                  ),
                  SizedBox(height: wide ? 26 : 13),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide) ...[
                          Align(
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: 196,
                              child: Glass(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final destination
                                        in Destination.values)
                                      ListTile(
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            15,
                                          ),
                                        ),
                                        leading: Icon(
                                          selected == destination
                                              ? destination.selectedIcon
                                              : destination.icon,
                                        ),
                                        title: Text(destination.label),
                                        selected: selected == destination,
                                        selectedTileColor: const Color(
                                          0xff35294c,
                                        ),
                                        onTap: () => go(destination),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                        ],
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: motion(context, 220),
                            layoutBuilder: (current, previous) => Stack(
                              fit: StackFit.expand,
                              children: [
                                for (final child in previous)
                                  IgnorePointer(child: child),
                                ?current,
                              ],
                            ),
                            child: switch (selected) {
                              Destination.home => HomeView(
                                key: const ValueKey('home'),
                                family: family,
                                go: go,
                              ),
                              Destination.chat => ChatView(
                                key: const ValueKey('chat'),
                                family: family,
                                draft: draft,
                                sending: sending,
                                send: send,
                              ),
                              Destination.family => DirectoryView(
                                key: const ValueKey('directory'),
                                family: family,
                              ),
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!wide &&
                      MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                    const SizedBox(height: 7),
                    Glass(
                      padding: EdgeInsets.zero,
                      child: NavigationBar(
                        height: 66,
                        backgroundColor: Colors.transparent,
                        indicatorColor: const Color(0xff44335f),
                        selectedIndex: selected.index,
                        onDestinationSelected: (index) =>
                            go(Destination.values[index]),
                        destinations: [
                          for (final destination in Destination.values)
                            NavigationDestination(
                              icon: Icon(destination.icon),
                              selectedIcon: Icon(
                                destination.selectedIcon,
                                color: lavender,
                              ),
                              label: destination.label,
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.member, this.size = 46});
  final Member member;
  final double size;

  @override
  Widget build(BuildContext context) {
    const colors = [lavender, mint, Color(0xfff5bfbb), Color(0xfff4d68f)];
    final initials = member.name
        .trim()
        .split(RegExp(r'\s+'))
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: colors[(member.id - 1) % colors.length],
      foregroundColor: ink,
      child: Text(
        initials,
        style: TextStyle(fontSize: size * .35, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class FamilyHero extends StatelessWidget {
  const FamilyHero({super.key, required this.onChat});
  final VoidCallback onChat;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 580;
      return ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xff58436f)),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 1.065, end: 1),
                  duration: motion(context, 1200),
                  curve: Curves.easeOutCubic,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Image.asset(
                    heroAsset,
                    fit: BoxFit.cover,
                    alignment: compact
                        ? Alignment.centerRight
                        : const Alignment(1, -.55),
                    semanticLabel:
                        'Cartoon family laughing together on a purple sofa',
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: compact
                          ? Alignment.bottomCenter
                          : Alignment.centerLeft,
                      end: compact
                          ? Alignment.topCenter
                          : Alignment.centerRight,
                      stops: compact
                          ? const [0, .42, .85]
                          : const [0, .30, .72],
                      colors: const [
                        Color(0xff20142f),
                        Color(0xe8211634),
                        Color(0x0020142f),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(22, compact ? 172 : 66, 22, 23),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'MANZINI FAMILY',
                      style: TextStyle(
                        color: mint,
                        fontSize: 11,
                        letterSpacing: 2.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Together\nfeels like home.',
                      style: TextStyle(
                        fontSize: compact ? 34 : 54,
                        height: 1.02,
                        letterSpacing: -1.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 17),
                    FilledButton.icon(
                      onPressed: onChat,
                      icon: const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 17,
                      ),
                      label: const Text('Open family chat'),
                    ),
                    if (!compact) const SizedBox(height: 42),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class HomeView extends StatelessWidget {
  const HomeView({super.key, required this.family, required this.go});
  final Family family;
  final ValueChanged<Destination> go;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 14),
    children: [
      Text(
        'Hey, ${family.me?.name.split(' ').first ?? 'family'}',
        style: const TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w800,
          letterSpacing: -1,
        ),
      ),
      const Text(
        'Welcome to your family space.',
        style: TextStyle(color: muted, fontSize: 15),
      ),
      const SizedBox(height: 19),
      FamilyHero(onChat: () => go(Destination.chat)),
      const SizedBox(height: 18),
      LayoutBuilder(
        builder: (context, constraints) {
          final chat = Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Latest in chat',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (family.messages.isEmpty)
                  const Text(
                    'Start the conversation with a hello.',
                    style: TextStyle(color: muted),
                  )
                else ...[
                  Text(
                    family.messages.last.author,
                    style: const TextStyle(
                      color: lavender,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    family.messages.last.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 9),
                TextButton(
                  onPressed: () => go(Destination.chat),
                  child: const Text('View conversation'),
                ),
              ],
            ),
          );
          final circle = Glass(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your family',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 11),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final member in family.members.take(5))
                      Tooltip(
                        message: member.name,
                        child: Avatar(member: member, size: 36),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                TextButton(
                  onPressed: () => go(Destination.family),
                  child: const Text('View family members'),
                ),
              ],
            ),
          );
          if (constraints.maxWidth < 570) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [chat, const SizedBox(height: 12), circle],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: chat),
              const SizedBox(width: 16),
              Expanded(child: circle),
            ],
          );
        },
      ),
    ],
  );
}

class DirectoryView extends StatelessWidget {
  const DirectoryView({super.key, required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      const Text(
        'Your family',
        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
      ),
      Text(
        '${family.members.length} family members',
        style: const TextStyle(color: muted),
      ),
      if (family.me?.canInvite == true) ...[
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Invite family member'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => InviteDialog(family: family),
            ),
          ),
        ),
      ],
      const SizedBox(height: 18),
      for (final member in family.members) ...[
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Avatar(member: member),
            title: Text(
              member.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: member.id == family.me?.id ? const Text('You') : null,
          ),
        ),
        const SizedBox(height: 10),
      ],
    ],
  );
}

class ChatView extends StatelessWidget {
  const ChatView({
    super.key,
    required this.family,
    required this.draft,
    required this.sending,
    required this.send,
  });
  final Family family;
  final TextEditingController draft;
  final bool sending;
  final VoidCallback send;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Family chat',
        style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
      ),
      Text(
        '${family.members.length} family members',
        style: const TextStyle(color: muted),
      ),
      if (family.syncError case final error?)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      const SizedBox(height: 12),
      Expanded(
        child: Glass(
          padding: const EdgeInsets.all(10),
          child: family.messages.isEmpty
              ? const Center(
                  child: Text('Say hello to start the family conversation.'),
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(7),
                  itemCount: family.messages.length,
                  itemBuilder: (context, index) {
                    final message =
                        family.messages[family.messages.length - 1 - index];
                    return MessageBubble(
                      key: ValueKey(message.id),
                      message: message,
                      mine: family.me?.id == message.memberId,
                    );
                  },
                ),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: draft,
              minLines: 1,
              maxLines: 3,
              maxLength: 2000,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Message the family',
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: 9),
          ValueListenableBuilder(
            valueListenable: draft,
            builder: (context, value, _) => IconButton.filled(
              tooltip: 'Send message',
              onPressed: sending || value.text.trim().isEmpty ? null : send,
              icon: sending
                  ? const SizedBox.square(
                      dimension: 19,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ),
        ],
      ),
    ],
  );
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({super.key, required this.message, required this.mine});
  final Message message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final sentAt = message.sentAt.toLocal();
    final material = MaterialLocalizations.of(context);
    final time = material.formatTimeOfDay(TimeOfDay.fromDateTime(sentAt));
    final stamp = DateUtils.isSameDay(sentAt, DateTime.now())
        ? time
        : '${material.formatShortDate(sentAt)} · $time';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        margin: const EdgeInsets.only(bottom: 9),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
        decoration: BoxDecoration(
          color: mine ? const Color(0xff463260) : const Color(0xff2a2338),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              mine ? 'You' : message.author,
              style: const TextStyle(
                color: lavender,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(message.body),
            const SizedBox(height: 4),
            Text(stamp, style: const TextStyle(color: muted, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}
