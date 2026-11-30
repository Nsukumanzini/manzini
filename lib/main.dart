import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

// The SDK Material library keeps this app compatible across Flutter 3.x.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

import 'android_device_push.dart';
import 'app_brand.dart';
import 'browser_push.dart';
import 'chat_media.dart';
import 'entry.dart';
import 'family.dart';
import 'family_pages.dart';
import 'gallery.dart';
import 'glass_theme.dart';
import 'organizer.dart';
import 'palette.dart';
import 'social_pages.dart';
import 'text_entry.dart';
import 'welcome.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ManziniApp());
}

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
        filledButtonTheme: FilledButtonThemeData(
          style: glassButtonStyle(filled: true),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: glassButtonStyle(filled: true),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(style: glassButtonStyle()),
        textButtonTheme: TextButtonThemeData(style: glassButtonStyle()),
        iconButtonTheme: IconButtonThemeData(
          style: glassButtonStyle(icon: true),
        ),
        cardTheme: CardThemeData(
          color: const Color(0xcfffffff),
          surfaceTintColor: Colors.transparent,
          shadowColor: const Color(0x42387498),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(21),
            side: const BorderSide(color: edge),
          ),
        ),
        listTileTheme: ListTileThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xffeaf5fd),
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
            colors: [Color(0xffd5efff), canvas, Color(0xffeffbfd)],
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
        colors: [paper, Color(0xfff6fbff)],
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      BrandMark(size: 44),
      SizedBox(width: 12),
      Text(
        'Manzini Family',
        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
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
    const mark = BrandMark(size: 190);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (MediaQuery.disableAnimationsOf(context))
            mark
          else
            AnimatedBuilder(
              animation: animation,
              child: mark,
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

class _FamilySpaceState extends State<FamilySpace> with WidgetsBindingObserver {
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
  bool devicePrompt = false;
  bool requestingDevice = false;
  bool checkingDevice = false;
  bool nativeAlertsAvailable = true;
  bool androidPermissionFlowStarted = false;
  int bannerRevision = 0;
  OverlayEntry? alertOverlay;
  Timer? alertTimer;
  UploadAttachment? attachment;
  final shownNotices = <int>{};
  bool noticeOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(openPushDestination(Uri.base.queryParameters));
      unawaited(checkDeviceAlerts());
      if (isAndroidApp) {
        listenForAndroidNotifications(
          (data) => unawaited(openPushDestination(data)),
        );
        unawaited(openInitialAndroidNotification());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && isAndroidApp) {
      unawaited(checkDeviceAlerts());
    }
  }

  Future<void> checkDeviceAlerts() async {
    if (checkingDevice ||
        requestingDevice ||
        (!isAndroidApp && !browserPushSupported)) {
      return;
    }
    checkingDevice = true;
    try {
      final available = !isAndroidApp || await androidDevicePushSupported();
      var enabled = false;
      if (available) {
        try {
          enabled = await widget.family.devicePushEnabled();
        } catch (_) {}
      }
      if (!mounted || requestingDevice) return;
      setState(() {
        nativeAlertsAvailable = available;
        devicePrompt = !enabled;
      });
      final resumeAndroidSetup =
          isAndroidApp &&
          available &&
          !enabled &&
          androidPermissionFlowStarted &&
          await androidAlertsAllowed();
      if ((!isAndroidApp && !enabled && browserPushPermissionGranted) ||
          resumeAndroidSetup) {
        await enableDeviceAlerts();
      }
    } finally {
      checkingDevice = false;
    }
  }

  Future<void> enableDeviceAlerts() async {
    if (requestingDevice) return;
    setState(() => requestingDevice = true);
    if (isAndroidApp) androidPermissionFlowStarted = true;
    try {
      await widget.family.enableDevicePush();
      androidPermissionFlowStarted = false;
      if (mounted) setState(() => devicePrompt = false);
    } catch (error) {
      if (mounted) {
        showBanner(
          error is ApiFailure
              ? error.message
              : 'Allow alerts in your device settings.',
          Icons.notifications_outlined,
        );
      }
    } finally {
      if (mounted) setState(() => requestingDevice = false);
    }
  }

  void dismissBanner() {
    alertTimer?.cancel();
    alertOverlay?.remove();
    alertOverlay = null;
  }

  void showBanner(
    String text,
    IconData icon, {
    String title = 'Manzini Family',
    VoidCallback? onOpen,
  }) {
    dismissBanner();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final entry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.paddingOf(context).top + 8,
        left: 10,
        right: 10,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Material(
              color: Colors.transparent,
              child: LiquidChatSurface(
                child: ListTile(
                  leading: _ChatEmblem(icon: icon),
                  title: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(text, style: const TextStyle(color: ink)),
                  onTap: onOpen == null
                      ? null
                      : () {
                          dismissBanner();
                          onOpen();
                        },
                  trailing: IconButton(
                    tooltip: 'Dismiss alert',
                    onPressed: dismissBanner,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    alertOverlay = entry;
    overlay.insert(entry);
    alertTimer = Timer(const Duration(seconds: 5), dismissBanner);
  }

  void showOrganizerPopup() {
    if (noticeOpen || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final family = widget.family;
    final member = family.me?.id;
    final notice = family.notices.reversed
        .where(
          (item) =>
              member != null &&
              item.organizerId != member &&
              (item.targetId == null || item.targetId == member) &&
              (item.persistent || !item.viewed) &&
              !shownNotices.contains(item.id),
        )
        .firstOrNull;
    if (notice == null) return;
    noticeOpen = true;
    shownNotices.add(notice.id);
    unawaited(presentNotice(notice));
  }

  Future<void> presentNotice(FamilyNotice notice) async {
    try {
      if (!notice.persistent) {
        try {
          if (!await widget.family.markNoticeViewed(notice.id)) return;
        } catch (_) {
          // The popup can still be displayed during a temporary connection loss.
        }
      }
      if (!mounted || widget.family.me == null) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          icon: const Icon(Icons.campaign_outlined, color: accent),
          title: Text(notice.title),
          content: SingleChildScrollView(child: Text(notice.body)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
    } finally {
      noticeOpen = false;
      if (mounted) syncVisibleActivity();
    }
  }

  void showUpdates() => openPage(
    UpdatesPage(
      family: widget.family,
      open: (item) {
        Navigator.of(context).pop();
        switch (item['kind']) {
          case 'event':
            go(Destination.calendar);
          case 'like':
            go(Destination.gallery);
            unawaited(openPhotoComments(item['source_id'] as int));
          case 'report':
            if (widget.family.me?.canInvite == true) {
              openPage(ReportCenter(family: widget.family));
            }
          case 'notice':
            final notice = widget.family.notices
                .where((entry) => entry.id == item['source_id'])
                .firstOrNull;
            if (notice != null) {
              showDialog<void>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: Text(notice.title),
                  content: SingleChildScrollView(child: Text(notice.body)),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
            }
        }
      },
    ),
  );

  Future<void> openInitialAndroidNotification() async {
    try {
      final destination = await launchNotification();
      if (destination != null && mounted) {
        await openPushDestination(destination);
      }
    } catch (_) {
      // The notification can be absent on an ordinary app launch.
    }
  }

  Future<void> openPushDestination(Map<String, String> data) async {
    switch (data['open']) {
      case 'chats':
        final peerId = int.tryParse(data['peer'] ?? '');
        final peer = widget.family.accounts
            .where((entry) => entry.id == peerId)
            .firstOrNull;
        openConversation(peer);
      case 'calendar':
        go(Destination.calendar);
      case 'updates':
        showUpdates();
      case 'gallery':
        go(Destination.gallery);
        final photoId = int.tryParse(data['photo'] ?? '');
        if (photoId != null) await openPhotoComments(photoId);
    }
  }

  Future<void> openPhotoComments(int photoId) async {
    try {
      final photo = await widget.family.photoById(photoId);
      if (mounted && photo != null) {
        openPage(PhotoCommentsPage(family: widget.family, photo: photo));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open the photo. Try again from the gallery.',
            ),
          ),
        );
      }
    }
  }

  Future<void> openCommentActivity() async {
    go(Destination.gallery);
    final entry = widget.family.activity['comments'];
    if (entry == null) return;
    try {
      final photoId = await widget.family.commentPhotoId(entry.latest);
      if (mounted && photoId != null) await openPhotoComments(photoId);
    } catch (_) {
      // Keep the gallery available when the comment no longer exists.
    }
  }

  int badge(Destination destination) => switch (destination) {
    Destination.gallery => widget.family.galleryUnread,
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
    return destinationBadge(destination, count, icon);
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
      showOrganizerPopup();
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

      final messages = <String>[];
      for (final entry in family.activity.entries) {
        final previous = latestActivity[entry.key] ?? 0;
        if (entry.value.latest <= previous) continue;
        latestActivity[entry.key] = entry.value.latest;
        messages.add(entry.key);
      }
      final foreground =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
          WidgetsBinding.instance.lifecycleState == null;
      final alert = activityStarted && foreground && messages.isNotEmpty;
      activityStarted = true;
      if (alert) {
        final key = messages.first;
        final (text, icon) = switch (key) {
          'gallery' => ('New photos in the family feed', Icons.photo_outlined),
          'comments' => (
            'New comment on a family photo',
            Icons.mode_comment_outlined,
          ),
          'updates' => ('There’s a new family update', Icons.campaign_outlined),
          'family' => ('New message in the family chat', Icons.groups_outlined),
          _ => ('You have a new direct message', Icons.chat_bubble_outline),
        };
        final latest = latestActivity[key]!;
        final revision = ++bannerRevision;
        unawaited(
          widget.family.activityPreview(key, latest).then((preview) {
            final lifecycle = WidgetsBinding.instance.lifecycleState;
            if (!mounted ||
                revision != bannerRevision ||
                (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
              return;
            }
            showBanner(
              preview?.body ?? text,
              icon,
              title: preview?.title ?? 'Manzini Family',
              onOpen: showActivity,
            );
          }),
        );
      }
    });
  }

  void showActivity() => openPage(
    ActivityPage(
      family: widget.family,
      onOpen: (stream) {
        if (stream == 'updates') {
          showUpdates();
          return;
        }
        if (stream == 'comments') {
          unawaited(openCommentActivity());
          return;
        }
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
      if (widget.family.chatPeer?.id != peer?.id) {
        draft.clear();
        attachment = null;
      }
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
      attachment = null;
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
    final file = attachment;
    if (sending || (body.isEmpty && file == null)) return;
    setState(() => sending = true);
    try {
      await widget.family.send(body, file: file);
      if (mounted) {
        if (draft.text == original) draft.clear();
        if (identical(attachment, file)) setState(() => attachment = null);
      }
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
    WidgetsBinding.instance.removeObserver(this);
    dismissBanner();
    listenForAndroidNotifications(null);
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
                        icon: UnreadPulse(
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
                          offlineKey: me.avatarPath == null
                              ? null
                              : family.offlineImageKey(me.avatarPath!),
                        ),
                      ),
                    ],
                  ),
                  if (family.offline)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: LiquidChatSurface(
                        child: const ListTile(
                          dense: true,
                          leading: Icon(Icons.cloud_off_rounded, color: muted),
                          title: Text('Offline · showing saved family data'),
                        ),
                      ),
                    ),
                  if (selected == Destination.gallery &&
                      devicePrompt &&
                      MediaQuery.viewInsetsOf(context).bottom == 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: LiquidChatSurface(
                        child: ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.notifications_active_outlined,
                            color: accent,
                          ),
                          title: Text(
                            nativeAlertsAvailable
                                ? 'Get family alerts when the app is closed'
                                : 'Use the web app for alerts when closed',
                          ),
                          trailing: TextButton(
                            onPressed: requestingDevice
                                ? null
                                : nativeAlertsAvailable
                                ? enableDeviceAlerts
                                : openAndroidWebApp,
                            child: Text(
                              nativeAlertsAvailable
                                  ? 'Allow notifications'
                                  : 'Open web app',
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.iOS &&
                      !browserPushSupported)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: TextButton.icon(
                        icon: const Icon(
                          Icons.add_to_home_screen_rounded,
                          size: 18,
                        ),
                        label: const Text(
                          'Add to Home Screen for device alerts',
                        ),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (dialog) => AlertDialog(
                            title: const Text('Enable iPhone alerts'),
                            content: const Text(
                              'In Safari, tap Share, then Add to Home Screen. Open Manzini Family from the Home Screen and tap Allow alerts.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialog),
                                child: const Text('Got it'),
                              ),
                            ],
                          ),
                        ),
                      ),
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
                                        selectedTileColor: waterTint,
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
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 490,
                                      ),
                                      child: ChatModeSelector(
                                        direct: directTab,
                                        familyUnread: family.unread('family'),
                                        directUnread:
                                            family.chatUnread -
                                            family.unread('family'),
                                        onChanged: changeChatTab,
                                      ),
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
                                                    attachment = null;
                                                    directPeer = null;
                                                    updateVisibleChat();
                                                  })
                                                : null,
                                            newMessagesFrom: newMessagesFrom,
                                            draft: draft,
                                            sending: sending,
                                            attachment: attachment,
                                            onAttach: (file) => setState(
                                              () => attachment = file,
                                            ),
                                            onRemoveAttachment: () => setState(
                                              () => attachment = null,
                                            ),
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
                                              'Organizer dashboard',
                                            ),
                                            trailing: const Icon(
                                              Icons.chevron_right,
                                            ),
                                            onTap: () => openPage(
                                              OrganizerDashboard(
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
                    FamilyBottomBar(
                      selected: selected,
                      onSelect: go,
                      badge: badge,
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
  const Avatar({
    super.key,
    required this.member,
    this.size = 46,
    this.url,
    this.offlineKey,
  });
  final Member member;
  final double size;
  final String? url;
  final String? offlineKey;

  @override
  Widget build(BuildContext context) {
    const colors = [waterTint, aquaTint, Color(0xfffce3df), Color(0xfffbefcf)];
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
      child: url == null && offlineKey == null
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
                child: NetworkPhoto(url: url, offlineKey: offlineKey),
              ),
            ),
    );
  }
}

class DirectoryView extends StatefulWidget {
  const DirectoryView({super.key, required this.family, this.onChat});
  final Family family;
  final ValueChanged<Member>? onChat;

  @override
  State<DirectoryView> createState() => _DirectoryViewState();
}

class _DirectoryViewState extends State<DirectoryView> {
  final search = TextEditingController();
  Family get family => widget.family;
  ValueChanged<Member>? get onChat => widget.onChat;
  @override
  void initState() {
    super.initState();
    search.addListener(searchChanged);
  }

  void searchChanged() => setState(() {});
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      if (onChat == null)
        PageHeading('Your family', '${family.members.length} family members')
      else
        LiquidChatSurface(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const _ChatEmblem(icon: Icons.chat_bubble_outline_rounded),
                const SizedBox(width: 14),
                Expanded(
                  child: PageHeading(
                    'Direct messages',
                    'Choose a family member to chat privately.',
                  ),
                ),
              ],
            ),
          ),
        ),
      if (onChat != null) ...[
        const SizedBox(height: 10),
        AppTextField(
          controller: search,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: 'Search family members',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
      ],
      const SizedBox(height: 18),
      if (onChat != null && family.members.length <= 1)
        const Glass(
          child: Text(
            'Direct conversations appear here when other family members register.',
          ),
        ),
      for (final member in family.members.where(
        (member) =>
            onChat == null ||
            (member.id != family.me?.id &&
                member.name.toLowerCase().contains(
                  search.text.trim().toLowerCase(),
                )),
      )) ...[
        LiquidChatSurface(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 5,
            ),
            leading: Avatar(
              member: member,
              url: family.imageUrl(member.avatarPath),
              offlineKey: member.avatarPath == null
                  ? null
                  : family.offlineImageKey(member.avatarPath!),
            ),
            title: Text(
              member.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: member.id == family.me?.id
                ? const Text('You')
                : member.birthday == null
                ? null
                : Text(
                    MaterialLocalizations.of(
                      context,
                    ).formatShortMonthDay(member.birthday!),
                  ),
            trailing: onChat == null
                ? null
                : Badge.count(
                    count: family.unread('direct:${member.id}'),
                    isLabelVisible: family.unread('direct:${member.id}') > 0,
                    child: IconButton(
                      tooltip: 'Chat with ${member.name}',
                      icon: const Icon(
                        Icons.chat_bubble_outline,
                        color: accent,
                      ),
                      onPressed: () => onChat!(member),
                    ),
                  ),
            onTap: () => openMemberProfile(context, family, member.id),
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
    required this.attachment,
    required this.onAttach,
    required this.onRemoveAttachment,
    required this.send,
    this.peer,
    this.onBack,
    this.newMessagesFrom,
  });

  final Family family;
  final TextEditingController draft;
  final bool sending;
  final UploadAttachment? attachment;
  final ValueChanged<UploadAttachment> onAttach;
  final VoidCallback onRemoveAttachment;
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
    return LiquidChatSurface(
      child: Column(
        children: [
          FrostedChatBar(
            padding: EdgeInsets.fromLTRB(
              13,
              keyboardOpen ? 6 : 14,
              14,
              keyboardOpen ? 6 : 14,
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
                  IconButton(
                    tooltip: 'View ${member.name}’s profile',
                    onPressed: () =>
                        openMemberProfile(context, family, member.id),
                    icon: Avatar(
                      member: member,
                      url: family.imageUrl(member.avatarPath),
                      offlineKey: member.avatarPath == null
                          ? null
                          : family.offlineImageKey(member.avatarPath!),
                    ),
                  )
                else
                  const _ChatEmblem(icon: Icons.groups_rounded),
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
                if (peer == null && !keyboardOpen && family.members.isNotEmpty)
                  _FamilyAvatarStack(family: family),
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
                        : Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ChatEmblem(
                                  icon: peer == null
                                      ? Icons.waving_hand_outlined
                                      : Icons.chat_bubble_outline,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Start the conversation',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  peer == null
                                      ? 'Say hello to the family.'
                                      : 'Say hello to ${peer!.name}.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: muted),
                                ),
                              ],
                            ),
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
                            family: family,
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
          if (attachment case final file?)
            ListTile(
              dense: true,
              leading: const Icon(Icons.attach_file_rounded, color: accent),
              title: Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Remove attachment',
                onPressed: sending ? null : onRemoveAttachment,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          FrostedChatBar(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ChatFileButton(attach: onAttach, enabled: !sending),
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
                    onPressed:
                        sending ||
                            (value.text.trim().isEmpty && attachment == null)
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
    required this.family,
    required this.message,
    required this.mine,
    required this.author,
    required this.avatarUrl,
    required this.groupStart,
  });
  final Family family;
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
                      child: Avatar(
                        member: author!,
                        size: 31,
                        url: avatarUrl,
                        offlineKey: author?.avatarPath == null
                            ? null
                            : family.offlineImageKey(author!.avatarPath!),
                      ),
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
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: mine
                      ? const [Color(0xff0862a8), Color(0xff084b87)]
                      : const [Color(0xfaffffff), Color(0xdaeaf6fd)],
                ),
                border: Border.all(
                  color: mine
                      ? const Color(0x60ffffff)
                      : const Color(0xffd8eaf4),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x12315b7f),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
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
                      style: TextStyle(
                        color: mine ? const Color(0xffe3f5ff) : accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  if (message.attachment case final file?)
                    ChatAttachmentTile(family: family, file: file, mine: mine),
                  if (message.body.isNotEmpty)
                    Text(
                      message.body,
                      style: TextStyle(height: 1.35, color: mine ? paper : ink),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        time,
                        style: TextStyle(
                          color: mine ? const Color(0xffe6f6ff) : muted,
                          fontSize: 11,
                        ),
                      ),
                      if (mine)
                        Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Tooltip(
                            message: message.pending
                                ? 'Waiting to sync'
                                : 'Sent',
                            child: Icon(
                              message.pending ? Icons.sync : Icons.check,
                              size: 13,
                              color: Colors.white,
                            ),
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

class LiquidChatSurface extends StatelessWidget {
  const LiquidChatSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(25),
      boxShadow: const [
        BoxShadow(
          color: Color(0x16205782),
          blurRadius: 25,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(25),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xffd5eaf7)),
          borderRadius: BorderRadius.circular(25),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xfff7fcff), Color(0xffd6efff), Color(0xffe6f8fc)],
              stops: [0, .58, 1],
            ),
          ),
          child: Material(color: Colors.transparent, child: child),
        ),
      ),
    ),
  );
}

class FrostedChatBar extends StatelessWidget {
  const FrostedChatBar({super.key, required this.padding, required this.child});
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xdefFFFFF), Color(0x9ef4fbff)],
          ),
        ),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class ChatModeSelector extends StatelessWidget {
  const ChatModeSelector({
    super.key,
    required this.direct,
    required this.familyUnread,
    required this.directUnread,
    required this.onChanged,
  });
  final bool direct;
  final int familyUnread;
  final int directUnread;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => LiquidChatSurface(
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: Row(
        children: [
          for (final directOption in [false, true]) ...[
            if (directOption) const SizedBox(width: 4),
            Expanded(
              child: Semantics(
                selected: direct == directOption,
                child: TextButton.icon(
                  onPressed: () => onChanged(directOption),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    backgroundColor: direct == directOption
                        ? const Color(0xfaffffff)
                        : Colors.transparent,
                    foregroundColor: direct == directOption ? accent : muted,
                    elevation: direct == directOption ? 2 : 0,
                    shadowColor: const Color(0x3a216a96),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(19),
                    ),
                    textStyle: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  icon: UnreadPulse(
                    count: directOption ? directUnread : familyUnread,
                    child: Icon(
                      directOption
                          ? Icons.chat_bubble_outline_rounded
                          : Icons.groups_outlined,
                    ),
                  ),
                  label: Text(directOption ? 'Chat' : 'Family'),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

class _ChatEmblem extends StatelessWidget {
  const _ChatEmblem({required this.icon});
  final IconData icon;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xffd3edff)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xfff4fbff), Color(0xffd2ebfd)],
      ),
    ),
    child: SizedBox.square(
      dimension: 46,
      child: Icon(icon, color: accent, size: 24),
    ),
  );
}

class _FamilyAvatarStack extends StatelessWidget {
  const _FamilyAvatarStack({required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) {
    final preview = family.members.take(3).toList(growable: false);
    return ExcludeSemantics(
      child: SizedBox(
        width: 32.0 + (preview.length - 1) * 18,
        height: 34,
        child: Stack(
          children: [
            for (var i = 0; i < preview.length; i++)
              Positioned(
                right: i * 18,
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: paper,
                  child: Avatar(
                    member: preview[i],
                    size: 28,
                    url: family.imageUrl(preview[i].avatarPath),
                    offlineKey: preview[i].avatarPath == null
                        ? null
                        : family.offlineImageKey(preview[i].avatarPath!),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget destinationBadge(Destination destination, int count, Widget child) {
  if (destination == Destination.chats) {
    return UnreadPulse(count: count, child: child);
  }
  return count == 0 ? child : Badge.count(count: count, child: child);
}

class FamilyBottomBar extends StatelessWidget {
  const FamilyBottomBar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.badge,
  });
  final Destination selected;
  final ValueChanged<Destination> onSelect;
  final int Function(Destination) badge;
  @override
  Widget build(BuildContext context) => LiquidChatSurface(
    child: FrostedChatBar(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      child: Row(
        children: [
          for (final destination in Destination.values)
            Expanded(
              child: Semantics(
                selected: selected == destination,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onSelect(destination),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        destinationBadge(
                          destination,
                          badge(destination),
                          Container(
                            width: 44,
                            height: 33,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: selected == destination
                                    ? const [
                                        Color(0xffe4f4ff),
                                        Color(0xffa5deff),
                                      ]
                                    : const [
                                        Color(0xfaffffff),
                                        Color(0x8ed6eafa),
                                      ],
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x3820567c),
                                  blurRadius: 4,
                                  offset: Offset(0, 3),
                                ),
                              ],
                              border: Border.all(
                                color: const Color(0xd0ffffff),
                              ),
                            ),
                            child: Icon(
                              selected == destination
                                  ? destination.selectedIcon
                                  : destination.icon,
                              color: selected == destination ? accent : muted,
                              size: 21,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          destination.label,
                          style: TextStyle(
                            color: selected == destination ? accent : ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
