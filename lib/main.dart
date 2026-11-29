import 'dart:async';
import 'dart:math' as math;

// The SDK Material library keeps this app compatible across Flutter 3.x.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family.dart';
import 'family_pages.dart';
import 'gallery.dart';
import 'invite_page.dart';
import 'palette.dart';
import 'text_entry.dart';
import 'welcome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ManziniApp());
}

const splashAsset = 'assets/splash-family.webp';

class ManziniApp extends StatefulWidget {
  const ManziniApp({super.key});

  @override
  State<ManziniApp> createState() => _ManziniAppState();
}

class _ManziniAppState extends State<ManziniApp> {
  final family = Family();
  final navigator = GlobalKey<NavigatorState>();
  bool wasSignedIn = false;

  void closeAccountPages() {
    if (family.me != null) {
      wasSignedIn = true;
    } else if (wasSignedIn) {
      wasSignedIn = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && family.me == null) {
          navigator.currentState?.popUntil((route) => route.isFirst);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    family.addListener(closeAccountPages);
    unawaited(family.initialize());
  }

  @override
  void dispose() {
    family.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigator,
      title: 'Manzini Family',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: canvas,
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: accent,
              brightness: Brightness.light,
            ).copyWith(
              primary: accent,
              onPrimary: paper,
              surface: paper,
              onSurface: ink,
              outlineVariant: edge,
            ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xfff6f1fc),
          labelStyle: const TextStyle(color: muted),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(15),
            borderSide: const BorderSide(color: edge),
          ),
        ),
      ),
      builder: (context, child) =>
          appKeyboardViewport(child ?? const SizedBox.shrink()),
      home: ListenableBuilder(
        listenable: family,
        builder: (context, _) {
          final duration = motion(context, 140);
          return AnimatedSwitcher(
            duration: duration,
            child: !family.ready
                ? const Stage(key: ValueKey('splash'), child: Splash())
                : family.me == null
                ? Stage(
                    key: const ValueKey('entry'),
                    child: Entry(family: family),
                  )
                : family.welcoming
                ? Stage(
                    key: const ValueKey('welcome'),
                    child: WelcomePage(family: family),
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
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.dark,
    child: Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.65, -0.85),
            radius: 1.3,
            colors: [Color(0xffeee5fb), canvas, Color(0xfff1f8f5)],
          ),
        ),
        child: SafeArea(child: SizedBox.expand(child: child)),
      ),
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
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: edge),
      borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [paper, Color(0xfffbf7ff)],
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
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

class Splash extends StatefulWidget {
  const Splash({super.key});

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      animation.stop();
    } else if (!animation.isAnimating) {
      animation.repeat();
    }
  }

  @override
  void dispose() {
    animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const familyArt = Image(
      image: AssetImage(splashAsset),
      height: 205,
      width: 205,
      fit: BoxFit.contain,
      semanticLabel: 'Cartoon family waving hello',
    );
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (MediaQuery.disableAnimationsOf(context))
            familyArt
          else
            AnimatedBuilder(
              animation: animation,
              child: familyArt,
              builder: (context, child) {
                final turn = animation.value * math.pi * 2;
                return Transform.translate(
                  offset: Offset(0, -5 * math.sin(turn)),
                  child: Transform.rotate(
                    angle: .025 * math.sin(turn + .5),
                    child: child,
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
          const Text(
            'Manzini Family',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class Entry extends StatefulWidget {
  const Entry({super.key, required this.family});
  final Family family;

  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  final name = TextEditingController();
  final password = TextEditingController();
  final invitation = TextEditingController();
  DateTime? birthday;
  Uint8List? avatar;
  bool pickingPhoto = false;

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
    setState(() => pickingPhoto = true);
    try {
      final bytes = await selectFamilyPhoto(avatar: true);
      if (mounted && bytes != null) setState(() => avatar = bytes);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => pickingPhoto = false);
    }
  }

  bool busy = false;
  bool reveal = false;
  bool signUp = false;
  String? error;

  Future<void> submit() async {
    if (busy || pickingPhoto) return;
    if (signUp &&
        (birthday == null ||
            invitation.text.trim().isEmpty ||
            password.text.length < 8)) {
      setState(
        () => error =
            'Choose your birth date and enter your invitation code and a password of at least 8 characters.',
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
        name.text,
        password.text,
        signUp: signUp,
        invitation: invitation.text,
        birthday: signUp ? birthday : null,
        avatar: signUp ? avatar : null,
      );
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => error = failure.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void switchScreen() {
    dismissAppKeyboard(context);
    setState(() {
      signUp = !signUp;
      reveal = false;
      error = null;
      password.clear();
    });
  }

  @override
  void dispose() {
    name.dispose();
    password.dispose();
    invitation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        MediaQuery.sizeOf(context).height < 525;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Glass(
            padding: EdgeInsets.all(compact ? 18 : 25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Brand(),
                SizedBox(height: compact ? 12 : 18),
                if (signUp)
                  Center(
                    child: Column(
                      children: [
                        IconButton.filledTonal(
                          tooltip: 'Choose an optional profile photo',
                          iconSize: 36,
                          onPressed: busy || pickingPhoto ? null : choosePhoto,
                          icon: avatar == null
                              ? const Icon(Icons.add_a_photo_outlined)
                              : CircleAvatar(
                                  radius: 32,
                                  backgroundImage: MemoryImage(avatar!),
                                ),
                        ),
                        TextButton(
                          onPressed: busy || pickingPhoto ? null : choosePhoto,
                          child: Text(
                            pickingPhoto
                                ? 'Opening photos…'
                                : 'Profile photo (optional)',
                          ),
                        ),
                        if (avatar != null)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => avatar = null),
                            child: const Text('Remove photo'),
                          ),
                      ],
                    ),
                  )
                else
                  SizedBox(
                    height: compact ? 0 : 105,
                    child: compact
                        ? null
                        : const Image(
                            image: AssetImage(splashAsset),
                            excludeFromSemantics: true,
                          ),
                  ),
                SizedBox(height: compact ? 0 : 10),
                Text(
                  signUp ? 'Register' : 'Welcome back',
                  style: const TextStyle(
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                if (widget.family.configured) ...[
                  Text(
                    signUp
                        ? 'Choose a nickname and password. You’ll need the invitation code from your family organizer.'
                        : 'Log in to your family space.',
                    style: const TextStyle(color: muted),
                  ),
                  const SizedBox(height: 20),
                  AutofillGroup(
                    child: Column(
                      children: [
                        AppTextField(
                          controller: name,
                          readOnly: busy,
                          autofillHints: const [AutofillHints.username],
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: signUp ? 'Nickname' : 'Name or nickname',
                            hintText: signUp
                                ? 'Malum Ntsako or mama lunghi'
                                : null,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (signUp) ...[
                          OutlinedButton.icon(
                            onPressed: busy ? null : chooseBirthday,
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(
                              birthday == null
                                  ? 'Date of birth'
                                  : 'Date of birth · ${MaterialLocalizations.of(context).formatShortDate(birthday!)}',
                            ),
                          ),
                          const SizedBox(height: 10),
                          AppTextField(
                            controller: invitation,
                            readOnly: busy,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Invitation code',
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        AppTextField(
                          controller: password,
                          readOnly: busy,
                          obscureText: !reveal,
                          autocorrect: false,
                          enableSuggestions: false,
                          autofillHints: [
                            signUp
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => submit(),
                          decoration: InputDecoration(
                            labelText: 'Password',
                            suffixIcon: IconButton(
                              tooltip: reveal
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: () => setState(() => reveal = !reveal),
                              icon: Icon(
                                reveal
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if ((error ?? widget.family.syncError)
                      case final message?) ...[
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      signUp
                          ? (busy ? 'Registering…' : 'Register')
                          : (busy ? 'Logging in…' : 'Log in'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: busy ? null : switchScreen,
                    child: Text(
                      signUp
                          ? 'Already registered? Log in'
                          : 'New to the family space? Register',
                    ),
                  ),
                  if (!signUp)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              dismissAppKeyboard(context);
                              showDialog<void>(
                                context: context,
                                builder: (dialog) => AlertDialog(
                                  title: const Text('Forgot password?'),
                                  content: const Text(
                                    'Ask your family organizer for a reset. They can give you a new password to log in with.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(dialog),
                                      child: const Text('Got it'),
                                    ),
                                  ],
                                ),
                              );
                            },
                      child: const Text('Forgot password?'),
                    ),
                ] else
                  const Text(
                    'Connect the family backend to continue.',
                    style: TextStyle(color: muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum Destination {
  gallery('Gallery', Icons.photo_library_outlined, Icons.photo_library_rounded),
  calendar(
    'Calendar',
    Icons.calendar_month_outlined,
    Icons.calendar_month_rounded,
  ),
  chats('Chats', Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded),
  more('More', Icons.more_horiz_rounded, Icons.more_horiz_rounded);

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
  Destination selected = Destination.gallery;
  final draft = TextEditingController();
  bool sending = false;
  bool signingOut = false;
  bool directTab = false;
  Member? directPeer;
  int? newMessagesFrom;
  final latestActivity = <String, int>{};
  bool activityStarted = false;
  bool checkingActivity = false;

  @override
  void initState() {
    super.initState();
    if (Uri.base.queryParameters['open'] == 'chats') {
      selected = Destination.chats;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.family.openChat();
      });
    }
  }

  int badge(Destination destination) => switch (destination) {
    Destination.gallery => widget.family.unread('gallery'),
    Destination.chats => widget.family.chatUnread,
    Destination.more => widget.family.unreadTotal,
    Destination.calendar => 0,
  };

  Widget destinationIcon(Destination destination, {bool active = false}) {
    final icon = Icon(
      active ? destination.selectedIcon : destination.icon,
      color: active ? accent : null,
    );
    final count = badge(destination);
    return count == 0 ? icon : Badge.count(count: count, child: icon);
  }

  String? get visibleChat => selected != Destination.chats
      ? null
      : !directTab
      ? 'family'
      : directPeer == null
      ? null
      : 'direct:${directPeer!.id}';

  void updateVisibleChat() {
    final family = widget.family;
    final stream = visibleChat;
    newMessagesFrom = stream == null ? null : family.activity[stream]?.first;
    if (stream == null) {
      family.closeChat();
    } else {
      family.openChat(directTab ? directPeer : null);
    }
  }

  void syncVisibleActivity() {
    if (checkingActivity) return;
    checkingActivity = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      checkingActivity = false;
      if (!mounted) return;
      final family = widget.family;
      if (!family.activityReady) return;
      final visible =
          (ModalRoute.of(context)?.isCurrent ?? true) &&
          (WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed ||
              WidgetsBinding.instance.lifecycleState == null);
      final watching = visible ? visibleChat : null;
      if (visible &&
          selected == Destination.gallery &&
          family.photos.isNotEmpty) {
        unawaited(family.markRead('gallery', family.photos.first.id));
      }
      if (watching != null && family.messages.isNotEmpty) {
        unawaited(family.markRead(watching, family.messages.last.id));
      }

      var newChat = false;
      var newPhoto = false;
      for (final entry in family.activity.entries) {
        final previous = latestActivity[entry.key] ?? 0;
        if (entry.value.latest <= previous) continue;
        latestActivity[entry.key] = entry.value.latest;
        if (entry.key == 'gallery') {
          newPhoto |= !visible || selected != Destination.gallery;
        } else {
          newChat |= entry.key != watching;
        }
      }
      final alert = activityStarted && family.showAlerts && visible;
      activityStarted = true;
      if (alert && (newChat || newPhoto)) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              newChat && newPhoto
                  ? 'New family messages and photos'
                  : newChat
                  ? 'New family message'
                  : 'New photo in the family gallery',
            ),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () =>
                  newChat ? showActivity() : go(Destination.gallery),
            ),
          ),
        );
      }
    });
  }

  void showActivity() => openPage(
    ActivityPage(
      family: widget.family,
      onOpen: (stream) {
        if (stream == 'gallery') {
          go(Destination.gallery);
          return;
        }
        final family = widget.family;
        final peer = stream == 'family'
            ? null
            : family.accounts
                  .where((member) => 'direct:${member.id}' == stream)
                  .firstOrNull;
        openConversation(peer);
      },
    ),
  );

  void openPage(Widget page) {
    dismissAppKeyboard(context);
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page)).then((_) {
      if (mounted) syncVisibleActivity();
    });
  }

  void openConversation(Member? peer) {
    dismissAppKeyboard(context);
    setState(() {
      if (widget.family.chatPeer?.id != peer?.id) draft.clear();
      selected = Destination.chats;
      directTab = peer != null;
      directPeer = peer;
      updateVisibleChat();
    });
  }

  void changeChatTab(bool direct) {
    if (directTab == direct) return;
    dismissAppKeyboard(context);
    setState(() {
      draft.clear();
      directTab = direct;
      if (direct) directPeer = null;
      updateVisibleChat();
    });
  }

  void go(Destination destination) {
    if (destination == selected) return;
    dismissAppKeyboard(context);
    setState(() {
      selected = destination;
      updateVisibleChat();
    });
  }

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
    syncVisibleActivity();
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
                      IconButton(
                        tooltip: 'Notifications',
                        onPressed: showActivity,
                        icon: family.unreadTotal == 0
                            ? const Icon(Icons.notifications_outlined)
                            : Badge.count(
                                count: family.unreadTotal,
                                child: const Icon(Icons.notifications_outlined),
                              ),
                      ),
                      IconButton(
                        tooltip: 'Open profile',
                        onPressed: () => openPage(ProfilePage(family: family)),
                        icon: Avatar(
                          member: me,
                          size: 38,
                          url: family.imageUrl(me.avatarPath),
                        ),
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
                                        leading: destinationIcon(
                                          destination,
                                          active: selected == destination,
                                        ),
                                        title: Text(destination.label),
                                        selected: selected == destination,
                                        selectedTileColor: lavenderTint,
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
                            duration: motion(context, 120),
                            layoutBuilder: (current, previous) => Stack(
                              fit: StackFit.expand,
                              children: [
                                for (final child in previous)
                                  IgnorePointer(child: child),
                                ?current,
                              ],
                            ),
                            child: switch (selected) {
                              Destination.gallery => GalleryView(
                                key: const ValueKey('gallery'),
                                family: family,
                              ),
                              Destination.calendar => CalendarPage(
                                key: const ValueKey('calendar'),
                                family: family,
                              ),
                              Destination.chats => Column(
                                key: const ValueKey('chats'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(
                                    child: SegmentedButton<bool>(
                                      segments: [
                                        ButtonSegment(
                                          value: false,
                                          label: const Text('Family'),
                                          icon: family.unread('family') == 0
                                              ? const Icon(
                                                  Icons.groups_outlined,
                                                )
                                              : Badge.count(
                                                  count: family.unread(
                                                    'family',
                                                  ),
                                                  child: const Icon(
                                                    Icons.groups_outlined,
                                                  ),
                                                ),
                                        ),
                                        ButtonSegment(
                                          value: true,
                                          label: const Text('Chat'),
                                          icon:
                                              family.chatUnread ==
                                                  family.unread('family')
                                              ? const Icon(
                                                  Icons.chat_bubble_outline,
                                                )
                                              : Badge.count(
                                                  count:
                                                      family.chatUnread -
                                                      family.unread('family'),
                                                  child: const Icon(
                                                    Icons.chat_bubble_outline,
                                                  ),
                                                ),
                                        ),
                                      ],
                                      selected: {directTab},
                                      showSelectedIcon: false,
                                      onSelectionChanged: (value) =>
                                          changeChatTab(value.first),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Expanded(
                                    child: directTab && directPeer == null
                                        ? DirectoryView(
                                            family: family,
                                            onChat: openConversation,
                                          )
                                        : ChatView(
                                            key: ValueKey(family.chatStream),
                                            family: family,
                                            peer: directTab ? directPeer : null,
                                            onBack: directTab
                                                ? () => setState(() {
                                                    draft.clear();
                                                    directPeer = null;
                                                    updateVisibleChat();
                                                  })
                                                : null,
                                            newMessagesFrom: newMessagesFrom,
                                            draft: draft,
                                            sending: sending,
                                            send: send,
                                          ),
                                  ),
                                ],
                              ),
                              Destination.more => ListView(
                                key: const ValueKey('more'),
                                children: [
                                  const PageHeading(
                                    'More',
                                    'Manage your family space and account.',
                                  ),
                                  const SizedBox(height: 16),
                                  Glass(
                                    child: Column(
                                      children: [
                                        ListTile(
                                          leading: const Icon(
                                            Icons.person_outline,
                                          ),
                                          title: const Text('Profile'),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => openPage(
                                            ProfilePage(family: family),
                                          ),
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                            Icons.settings_outlined,
                                          ),
                                          title: const Text('Settings'),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => openPage(
                                            SettingsPage(family: family),
                                          ),
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                            Icons.notifications_outlined,
                                          ),
                                          title: const Text('Notifications'),
                                          trailing: Badge.count(
                                            count: family.unreadTotal,
                                            isLabelVisible:
                                                family.unreadTotal > 0,
                                            child: const Icon(
                                              Icons.chevron_right,
                                            ),
                                          ),
                                          onTap: showActivity,
                                        ),
                                        ListTile(
                                          leading: const Icon(
                                            Icons.groups_outlined,
                                          ),
                                          title: const Text('Family members'),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => openPage(
                                            Scaffold(
                                              appBar: AppBar(
                                                title: const Text(
                                                  'Family members',
                                                ),
                                              ),
                                              body: ListenableBuilder(
                                                listenable: family,
                                                builder: (context, _) =>
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            18,
                                                          ),
                                                      child: DirectoryView(
                                                        family: family,
                                                      ),
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (me.canInvite)
                                          ListTile(
                                            leading: const Icon(
                                              Icons
                                                  .admin_panel_settings_outlined,
                                            ),
                                            title: const Text(
                                              'Manage family accounts',
                                            ),
                                            trailing: const Icon(
                                              Icons.chevron_right,
                                            ),
                                            onTap: () => openPage(
                                              AccountManagementPage(
                                                family: family,
                                              ),
                                            ),
                                          ),
                                        ListTile(
                                          leading: const Icon(Icons.logout),
                                          title: const Text('Log out'),
                                          enabled: !signingOut,
                                          onTap: signOut,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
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
                        indicatorColor: lavenderTint,
                        selectedIndex: selected.index,
                        onDestinationSelected: (index) =>
                            go(Destination.values[index]),
                        destinations: [
                          for (final destination in Destination.values)
                            NavigationDestination(
                              icon: destinationIcon(destination),
                              selectedIcon: destinationIcon(
                                destination,
                                active: true,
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
  const Avatar({super.key, required this.member, this.size = 46, this.url});
  final Member member;
  final double size;
  final String? url;

  @override
  Widget build(BuildContext context) {
    const colors = [lavenderTint, mint, Color(0xfffce3df), Color(0xfffbefcf)];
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
      child: url == null
          ? Text(
              initials,
              style: TextStyle(
                fontSize: size * .35,
                fontWeight: FontWeight.w800,
              ),
            )
          : ClipOval(
              child: SizedBox.square(
                dimension: size,
                child: NetworkPhoto(url: url),
              ),
            ),
    );
  }
}

class DirectoryView extends StatelessWidget {
  const DirectoryView({super.key, required this.family, this.onChat});
  final Family family;
  final ValueChanged<Member>? onChat;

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
            label: const Text('Add family member'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => InvitePage(family: family)),
            ),
          ),
        ),
      ],
      const SizedBox(height: 18),
      if (onChat != null && family.members.length <= 1)
        const Text('Invite a family member to start a direct conversation.'),
      for (final member in family.members.where(
        (member) => onChat == null || member.id != family.me?.id,
      )) ...[
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Avatar(
              member: member,
              url: family.imageUrl(member.avatarPath),
            ),
            title: Text(
              member.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: member.id == family.me?.id ? const Text('You') : null,
            trailing: onChat == null
                ? null
                : Badge.count(
                    count: family.unread('direct:${member.id}'),
                    isLabelVisible: family.unread('direct:${member.id}') > 0,
                    child: const Icon(Icons.chat_bubble_outline),
                  ),
            onTap: onChat == null ? null : () => onChat!(member),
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
    this.peer,
    this.onBack,
    this.newMessagesFrom,
  });

  final Family family;
  final TextEditingController draft;
  final bool sending;
  final VoidCallback send;
  final Member? peer;
  final VoidCallback? onBack;
  final int? newMessagesFrom;

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final membersById = {
      for (final member in family.accounts) member.id: member,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: edge),
        borderRadius: BorderRadius.circular(23),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              15,
              keyboardOpen ? 7 : 14,
              15,
              keyboardOpen ? 7 : 14,
            ),
            child: Row(
              children: [
                if (onBack != null)
                  IconButton(
                    tooltip: 'Back to chats',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back),
                  ),
                if (peer case final member?)
                  Avatar(
                    member: member,
                    url: family.imageUrl(member.avatarPath),
                  )
                else
                  const CircleAvatar(
                    backgroundColor: lavenderTint,
                    foregroundColor: accent,
                    child: Icon(Icons.forum_outlined, size: 21),
                  ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer?.name ?? 'Family chat',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        peer == null
                            ? '${family.members.length} family members'
                            : 'Direct conversation',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: edge),
          if (family.syncError case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: family.messages.isEmpty
                ? Center(
                    child: family.chatLoading
                        ? const SizedBox.square(
                            dimension: 23,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            'Say hello to start the conversation.',
                            style: TextStyle(color: muted),
                          ),
                  )
                : ListView.builder(
                    key: PageStorageKey('chat-${peer?.id ?? 'family'}'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 9),
                    itemCount: family.messages.length,
                    itemBuilder: (context, index) {
                      final i = family.messages.length - index - 1;
                      final message = family.messages[i];
                      final previous = i == 0 ? null : family.messages[i - 1];
                      final newDate =
                          previous == null ||
                          !DateUtils.isSameDay(
                            previous.sentAt.toLocal(),
                            message.sentAt.toLocal(),
                          );
                      final groupStart =
                          newDate ||
                          previous.memberId != message.memberId ||
                          message.sentAt.difference(previous.sentAt) >
                              const Duration(minutes: 4);
                      final author = membersById[message.memberId];
                      return Column(
                        key: ValueKey(message.id),
                        children: [
                          if (newDate)
                            DateDivider(date: message.sentAt.toLocal()),
                          if (newMessagesFrom != null &&
                              message.id >= newMessagesFrom! &&
                              (previous == null ||
                                  previous.id < newMessagesFrom!))
                            const ListTile(
                              dense: true,
                              title: Center(
                                child: Text(
                                  'New messages',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          MessageBubble(
                            message: message,
                            mine: message.memberId == family.me?.id,
                            author: author,
                            avatarUrl: family.imageUrl(author?.avatarPath),
                            groupStart: groupStart,
                          ),
                        ],
                      );
                    },
                  ),
          ),
          const Divider(height: 1, color: edge),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AppTextField(
                    controller: draft,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => send(),
                    decoration: InputDecoration(
                      labelText: peer == null
                          ? 'Message the family'
                          : 'Message ${peer!.name}',
                      counterText: '',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder(
                  valueListenable: draft,
                  builder: (context, value, _) => IconButton.filled(
                    tooltip: 'Send message',
                    onPressed: sending || value.text.trim().isEmpty
                        ? null
                        : send,
                    icon: sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class DateDivider extends StatelessWidget {
  const DateDivider({super.key, required this.date});
  final DateTime date;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        const Expanded(child: Divider(color: edge)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: Text(
            DateUtils.isSameDay(date, DateTime.now())
                ? 'Today'
                : MaterialLocalizations.of(context).formatMediumDate(date),
            style: const TextStyle(
              color: muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const Expanded(child: Divider(color: edge)),
      ],
    ),
  );
}

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.mine,
    required this.author,
    required this.avatarUrl,
    required this.groupStart,
  });
  final Message message;
  final bool mine;
  final Member? author;
  final String? avatarUrl;
  final bool groupStart;

  @override
  Widget build(BuildContext context) {
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(message.sentAt.toLocal()));
    return Padding(
      padding: EdgeInsets.only(top: groupStart ? 8 : 3, bottom: 2),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!mine) ...[
            SizedBox.square(
              dimension: 31,
              child: groupStart && author != null
                  ? ExcludeSemantics(
                      child: Avatar(member: author!, size: 31, url: avatarUrl),
                    )
                  : null,
            ),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 7),
              decoration: BoxDecoration(
                color: mine ? lavenderTint : const Color(0xfff4f1f7),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(!mine && groupStart ? 4 : 14),
                  topRight: Radius.circular(mine && groupStart ? 4 : 14),
                  bottomLeft: const Radius.circular(14),
                  bottomRight: const Radius.circular(14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (groupStart) ...[
                    Text(
                      mine ? 'You' : message.author,
                      style: const TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  Text(message.body, style: const TextStyle(height: 1.35)),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        time,
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                      if (mine)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Tooltip(
                            message: 'Sent',
                            child: Icon(Icons.check, size: 13, color: accent),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
