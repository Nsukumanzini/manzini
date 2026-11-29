import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'android_device_push.dart';
import 'browser_push.dart';

typedef Json = Map<String, dynamic>;

class Member {
  const Member(
    this.id,
    this.name, {
    this.userId,
    this.canInvite = false,
    this.avatarPath,
    this.disabled = false,
  });
  Member.fromJson(Json json)
    : this(
        json['id'] as int,
        json['name'] as String,
        userId: json['user_id'] as String,
        canInvite: json['can_invite'] as bool,
        avatarPath: json['avatar_path'] as String?,
        disabled: json['disabled_at'] != null,
      );

  final int id;
  final String name;
  final String? userId;
  final bool canInvite;
  final String? avatarPath;
  final bool disabled;
}

class FamilyPhoto {
  FamilyPhoto.fromJson(Json json)
    : id = json['id'] as int,
      path = json['object_path'] as String,
      author = (json['family_members'] as Json)['name'] as String,
      reactions = (json['family_photo_reactions'] as List? ?? const [])
          .map((row) => (row as Json)['member_id'] as int)
          .toSet(),
      createdAt = DateTime.parse(json['created_at'] as String);

  final int id;
  final String path;
  final String author;
  final DateTime createdAt;
  final Set<int> reactions;
}

class PhotoComment {
  PhotoComment.fromJson(Json row)
    : id = row['id'] as int,
      author = (row['family_members'] as Json)['name'] as String,
      body = row['body'] as String,
      createdAt = DateTime.parse(row['created_at'] as String);

  final int id;
  final String author;
  final String body;
  final DateTime createdAt;
}

class Message {
  const Message(this.id, this.memberId, this.author, this.body, this.sentAt);

  Message.fromJson(Json json)
    : this(
        json['id'] as int,
        json['member_id'] as int,
        (json['family_members'] as Json)['name'] as String,
        json['body'] as String,
        DateTime.parse(json['sent_at'] as String),
      );

  final int id;
  final int memberId;
  final String author;
  final String body;
  final DateTime sentAt;
}

class ApiFailure implements Exception {
  const ApiFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

class Family extends ChangeNotifier {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const _messageFields =
      'id, member_id, body, sent_at, family_members!inner(name)';
  static const _memberFields =
      'id, user_id, name, can_invite, avatar_path, disabled_at';
  static const _photoFields =
      'id, object_path, created_at, family_members!family_photos_member_id_fkey!inner(name), family_photo_reactions(member_id)';
  static const _pageSize = 30;

  SupabaseClient? _client;
  StreamSubscription<AuthState>? _authChanges;
  RealtimeChannel? _channel;
  Timer? _timer;
  int _sendVersion = 0;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _disposed = false;
  bool ready = false;
  String? syncError;
  Member? me;
  List<Member> accounts = [];
  List<Member> get members =>
      accounts.where((member) => !member.disabled).toList();
  Member? chatPeer;
  bool welcoming = false;
  String? welcomeNotice;
  bool showAlerts = true;
  bool activityReady = false;
  bool activityError = false;
  int calendarRevision = 0;
  Map<String, ({int count, int latest, int first})> activity = {};
  final _marking = <String>{};
  bool _loadingActivity = false;
  bool _activityAgain = false;
  String get chatStream =>
      chatPeer == null ? 'family' : 'direct:${chatPeer!.id}';
  int unread(String stream) => activity[stream]?.count ?? 0;
  int commentsRevision = 0;
  int get galleryUnread => unread('gallery') + unread('comments');
  int get chatUnread => activity.entries
      .where(
        (entry) => entry.key == 'family' || entry.key.startsWith('direct:'),
      )
      .fold(0, (total, entry) => total + entry.value.count);
  int get unreadTotal => chatUnread + galleryUnread;

  void finishWelcome() {
    welcoming = false;
    welcomeNotice = null;
    _notify();
  }

  Future<void> setAlerts(bool enabled) async {
    final member = me!.id;
    try {
      await _client!
          .from('family_notification_settings')
          .upsert({'member_id': member, 'show_alerts': enabled})
          .timeout(const Duration(seconds: 8));
      if (me?.id != member) return;
      showAlerts = enabled;
      _notify();
    } catch (_) {
      throw const ApiFailure('Could not save notification settings.');
    }
  }

  String? _androidRegisteredToken;

  Future<bool> devicePushEnabled() async {
    if (!isAndroidApp) return browserPushEnabled();
    final token = await androidDeviceToken(
      me!.userId!,
    ).timeout(const Duration(seconds: 8));
    if (token == null) return false;
    return _client!
        .rpc<bool>('family_android_push', params: {'address': token})
        .timeout(const Duration(seconds: 8));
  }

  Future<void> enableDevicePush() async {
    if (!isAndroidApp) return enableBrowserPush();
    final owner = me!.userId!;
    try {
      final token = await androidDeviceToken(
        owner,
        enable: true,
      ).timeout(const Duration(seconds: 60));
      if (token == null) {
        throw const ApiFailure('Allow notifications in Android settings.');
      }
      await _registerAndroidToken(owner, token);
    } on ApiFailure {
      rethrow;
    } catch (_) {
      try {
        await disableAndroidDevice();
      } catch (_) {}
      throw const ApiFailure('Could not enable Android notifications.');
    }
  }

  Future<void> _registerAndroidToken(String owner, String token) async {
    if (me?.userId != owner || _androidRegisteredToken == token) return;
    final saved = await _client!
        .rpc<bool>(
          'family_android_push',
          params: {'address': token, 'enabled': true},
        )
        .timeout(const Duration(seconds: 8));
    if (saved && me?.userId == owner) _androidRegisteredToken = token;
  }

  Future<void> _syncAndroidToken() async {
    final owner = me?.userId;
    if (!isAndroidApp || owner == null) return;
    try {
      final token = await androidDeviceToken(
        owner,
      ).timeout(const Duration(seconds: 5));
      if (token != null) await _registerAndroidToken(owner, token);
    } catch (_) {
      // Retry on the next foreground refresh.
    }
  }

  Future<void> disableDevicePush() async {
    if (!isAndroidApp) return disableBrowserPush();
    try {
      final token =
          _androidRegisteredToken ??
          await androidDeviceToken(
            me!.userId!,
          ).timeout(const Duration(seconds: 6));
      if (token != null) {
        await _client!
            .rpc<bool>(
              'family_android_push',
              params: {'address': token, 'enabled': false},
            )
            .timeout(const Duration(seconds: 6));
      }
    } finally {
      _androidRegisteredToken = null;
      await disableAndroidDevice();
    }
  }

  Future<bool> browserPushEnabled() async {
    if (!browserPushSupported) return false;
    final address = await browserPushEndpoint().timeout(
      const Duration(seconds: 5),
    );
    if (address == null) return false;
    return _client!
        .rpc<bool>('family_push_enabled', params: {'address': address})
        .timeout(const Duration(seconds: 6));
  }

  Future<void> enableBrowserPush() async {
    try {
      if (!await requestBrowserPushPermission().timeout(
        const Duration(seconds: 45),
      )) {
        throw const ApiFailure(
          'Allow notifications in your browser or device settings.',
        );
      }
      final key = await _client!
          .rpc<String?>('family_push_public_key')
          .timeout(const Duration(seconds: 6));
      if (key == null) {
        throw const ApiFailure(
          'Device notifications are temporarily unavailable.',
        );
      }
      final json =
          jsonDecode(
                await subscribeToBrowserPush(
                  key,
                ).timeout(const Duration(seconds: 12)),
              )
              as Json;
      final keys = json['keys'] as Json;
      await _client!
          .rpc<void>(
            'family_set_push',
            params: {
              'address': json['endpoint'],
              'browser_key': keys['p256dh'],
              'browser_auth': keys['auth'],
            },
          )
          .timeout(const Duration(seconds: 6));
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure(
        'Could not enable device notifications. Try again.',
      );
    }
  }

  Future<void> disableBrowserPush() async {
    if (!browserPushSupported) return;
    final address = await browserPushEndpoint().timeout(
      const Duration(seconds: 5),
    );
    if (address == null) return;
    await _client!
        .rpc<void>('family_set_push', params: {'address': address})
        .timeout(const Duration(seconds: 6));
    await unsubscribeFromBrowserPush().timeout(const Duration(seconds: 5));
  }

  Future<void> _loadNotificationSettings() async {
    final member = me?.id;
    if (member == null) return;
    try {
      final row = await _client!
          .from('family_notification_settings')
          .select('show_alerts')
          .eq('member_id', member)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
      if (me?.id != member || row == null) return;
      showAlerts = row['show_alerts'] as bool;
      _notify();
    } catch (_) {
      // Settings remain at their current values while offline.
    }
  }

  List<Message> messages = [];
  List<FamilyPhoto> photos = [];
  bool galleryLoading = false;
  bool morePhotos = false;
  bool chatLoading = false;
  bool _chatOpened = false;
  bool _chatLoaded = false;
  bool _rosterLoading = false;
  String? galleryError;
  final _imageLinks = <String, ({String url, DateTime expires})>{};

  String? imageUrl(String? path) => _imageLinks[path]?.url;
  StorageFileApi get _bucket => _client!.storage.from('family-photos');

  bool get configured => _url.isNotEmpty && _publishableKey.isNotEmpty;

  Future<void> initialize() async {
    try {
      if (configured) {
        await Supabase.initialize(
          url: _url,
          publishableKey: _publishableKey,
        ).timeout(const Duration(seconds: 8));
        if (_disposed) return;
        final client = _client = Supabase.instance.client;
        _authChanges = client.auth.onAuthStateChange.listen(
          (state) {
            if (state.event == AuthChangeEvent.signedOut) _clear();
          },
          onError: (Object _) {
            syncError =
                'Could not refresh your session. Check your connection.';
            _notify();
          },
        );
        if (client.auth.currentUser != null) {
          await _openSession();
        }
      }
    } catch (_) {
      syncError = 'Could not start the family space. Reload the app to retry.';
    } finally {
      ready = true;
      _notify();
    }
  }

  Future<void> authenticate(
    String name,
    String password, {
    required bool signUp,
    DateTime? birthday,
    Uint8List? avatar,
  }) async {
    final client = _client;
    if (client == null) {
      throw const ApiFailure(
        'Reload the app to reconnect to the family space.',
      );
    }
    if (name.trim().isEmpty || password.isEmpty) {
      throw const ApiFailure('Enter your name and password.');
    }
    try {
      final response = await client.functions
          .invoke(
            'family-login',
            body: {
              'name': name.trim(),
              'password': password,
              'intent': signUp ? 'register' : 'log_in',
              if (birthday != null) 'birthday': calendarDate(birthday),
            },
          )
          .timeout(const Duration(seconds: 20));
      await client.auth.recoverSession(jsonEncode(response.data));
      welcoming = signUp;
      await _openSession();
      if (me == null) {
        welcoming = false;
        throw ApiFailure(syncError ?? 'Could not open your family space.');
      }
      if (signUp && avatar != null) {
        try {
          await uploadPhoto(avatar, avatar: true);
        } catch (_) {
          welcomeNotice = 'Add your profile picture again from More → Profile.';
          _notify();
        }
      }
    } on FunctionException catch (error) {
      final details = error.details;
      throw ApiFailure(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Could not sign in. Check your details and try again.',
      );
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure('Could not reach the family space. Try again.');
    }
  }

  Future<void> _openSession() async {
    // The gallery request starts in parallel with the small profile request.
    unawaited(loadPhotos());
    await _loadRoster();
    _watch();
    unawaited(_syncAndroidToken());
    unawaited(_loadNotificationSettings());
    unawaited(loadActivity());
  }

  void _watch() {
    final client = _client;
    if (_disposed || me == null || _timer != null || client == null) return;
    _channel = client
        .channel('family-space')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_members',
          callback: (_) => unawaited(_loadRoster()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'family_messages',
          callback: (_) {
            if (_chatOpened) unawaited(refresh());
            unawaited(loadActivity());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'family_photos',
          callback: (_) {
            unawaited(loadPhotos());
            unawaited(loadActivity());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_photo_reactions',
          callback: (_) => unawaited(loadPhotos()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'family_photo_comments',
          callback: (_) {
            commentsRevision++;
            _notify();
            unawaited(loadActivity());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_events',
          callback: (_) {
            calendarRevision++;
            _notify();
          },
        )
        .subscribe();
    _timer = Timer.periodic(const Duration(seconds: 18), (_) {
      unawaited(_loadRoster());
      unawaited(loadPhotos());
      unawaited(_syncAndroidToken());
      if (_chatOpened) unawaited(refresh());
      unawaited(loadActivity());
    });
  }

  void openChat([Member? peer]) {
    if (!_chatOpened || chatPeer?.id != peer?.id) {
      messages = [];
      _chatLoaded = false;
      chatLoading = true;
    }
    chatPeer = peer;
    _chatOpened = true;
    unawaited(refresh());
  }

  void closeChat() {
    _chatOpened = false;
  }

  Future<void> loadActivity() async {
    final user = me?.id;
    if (user == null || _disposed) return;
    if (_loadingActivity) {
      _activityAgain = true;
      return;
    }
    _loadingActivity = true;
    try {
      final data = await _client!
          .rpc<Json>('family_activity')
          .timeout(const Duration(seconds: 10));
      if (me?.id != user) return;
      activityReady = true;
      activityError = false;
      activity = data.map((key, value) {
        final row = value as Json;
        return MapEntry(key, (
          count: row['count'] as int,
          latest: row['latest'] as int,
          first: row['first'] as int,
        ));
      });
      _notify();
    } catch (_) {
      if (me?.id == user) {
        activityError = true;
        _notify();
      }
    } finally {
      _loadingActivity = false;
      if (_activityAgain) {
        _activityAgain = false;
        unawaited(loadActivity());
      }
    }
  }

  Future<void> markRead(String stream, int displayedId) async {
    final item = activity[stream];
    if (item == null || item.latest > displayedId || !_marking.add(stream)) {
      return;
    }
    var saved = false;
    try {
      await _client!
          .rpc<void>(
            'family_mark_read',
            params: {'activity': stream, 'last_seen': item.latest},
          )
          .timeout(const Duration(seconds: 7));
      saved = true;
    } catch (_) {
      // Keep the badge until the marker has been saved.
    } finally {
      _marking.remove(stream);
      if (saved) unawaited(loadActivity());
    }
  }

  Future<DateTime?> birthday() async {
    final user = me?.id;
    if (user == null) return null;
    final row = await _client!
        .from('family_profiles')
        .select('birthday')
        .eq('member_id', user)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    return row == null ? null : DateTime.parse(row['birthday'] as String);
  }

  Future<List<Json>> events(DateTime date) => _client!
      .from('family_events')
      .select()
      .gte('event_day', calendarDate(DateTime(date.year, date.month)))
      .lt('event_day', calendarDate(DateTime(date.year, date.month + 1)))
      .order('event_day')
      .order('id')
      .timeout(const Duration(seconds: 8));

  Future<void> addEvent(DateTime day, String title) async {
    await _client!
        .from('family_events')
        .insert({
          'member_id': me!.id,
          'event_day': calendarDate(day),
          'title': title,
        })
        .timeout(const Duration(seconds: 8));
  }

  Future<void> removeEvent(int id) async {
    await _client!
        .from('family_events')
        .delete()
        .eq('id', id)
        .timeout(const Duration(seconds: 8));
  }

  Future<FamilyPhoto?> photoById(int id) async {
    final known = photos.where((photo) => photo.id == id).firstOrNull;
    if (known != null) return known;
    final row = await _client!
        .from('family_photos')
        .select(_photoFields)
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    if (row == null) return null;
    final photo = FamilyPhoto.fromJson(row);
    await _signImages([photo.path]);
    return photo;
  }

  Future<int?> commentPhotoId(int id) async {
    final row = await _client!
        .from('family_photo_comments')
        .select('photo_id')
        .eq('id', id)
        .maybeSingle()
        .timeout(const Duration(seconds: 8));
    return row?['photo_id'] as int?;
  }

  Future<List<PhotoComment>> loadPhotoComments(int photoId) async {
    final rows = await _client!
        .from('family_photo_comments')
        .select(
          'id, body, created_at, family_members!family_photo_comments_member_id_fkey!inner(name)',
        )
        .eq('photo_id', photoId)
        .order('id', ascending: false)
        .limit(100)
        .timeout(const Duration(seconds: 8));
    return rows.reversed.map(PhotoComment.fromJson).toList();
  }

  Future<void> postPhotoComment(int photoId, String body) async {
    try {
      await _client!
          .from('family_photo_comments')
          .insert({'photo_id': photoId, 'member_id': me!.id, 'body': body})
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm the comment. Check the conversation before retrying.',
      );
    }
  }

  Future<void> reactToPhoto(FamilyPhoto photo) async {
    final member = me!.id;
    try {
      final table = _client!.from('family_photo_reactions');
      if (photo.reactions.contains(member)) {
        await table
            .delete()
            .eq('photo_id', photo.id)
            .eq('member_id', member)
            .timeout(const Duration(seconds: 8));
      } else {
        await table
            .upsert({
              'photo_id': photo.id,
              'member_id': member,
            }, ignoreDuplicates: true)
            .timeout(const Duration(seconds: 8));
      }
      final rows = await _client!
          .from('family_photos')
          .select(_photoFields)
          .eq('id', photo.id)
          .single()
          .timeout(const Duration(seconds: 8));
      if (me?.id != member) return;
      final updated = FamilyPhoto.fromJson(rows);
      photos = [
        for (final current in photos)
          current.id == photo.id ? updated : current,
      ];
      _notify();
    } catch (_) {
      throw const ApiFailure('Could not update your reaction. Try again.');
    }
  }

  Future<String?> manageAccount(Member member, {required bool reset}) async {
    try {
      final client = _client!;
      final result = await client.functions
          .invoke(
            'family-manage',
            headers: {
              'Authorization':
                  'Bearer ${client.auth.currentSession!.accessToken}',
            },
            body: {'target': member.id, 'action': reset ? 'reset' : 'disable'},
          )
          .timeout(const Duration(seconds: 28));
      unawaited(_loadRoster());
      return (result.data as Json)['password'] as String?;
    } on FunctionException catch (error) {
      final details = error.details;
      throw ApiFailure(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Could not manage this account.',
      );
    } catch (_) {
      throw const ApiFailure('Could not manage this account. Try again.');
    }
  }

  Future<void> changePassword(String password) async {
    if (password.runes.length < 8 || utf8.encode(password).length > 72) {
      throw const ApiFailure('Choose a password between 8 and 72 characters.');
    }
    try {
      await _client!.auth
          .updateUser(UserAttributes(password: password))
          .timeout(const Duration(seconds: 10));
    } on AuthException catch (error) {
      throw ApiFailure(error.message);
    } catch (_) {
      throw const ApiFailure('Could not update your password. Try again.');
    }
  }

  Future<void> _loadRoster() async {
    final client = _client;
    final userId = client?.auth.currentUser?.id;
    if (_disposed || userId == null || _rosterLoading) return;
    _rosterLoading = true;
    try {
      final rows = await client!
          .from('family_members')
          .select(_memberFields)
          .order('id')
          .timeout(const Duration(seconds: 8));
      if (client.auth.currentUser?.id != userId) return;
      final roster = rows.map(Member.fromJson).toList();
      final wasSignedIn = me != null;
      me = roster
          .where((member) => member.userId == userId && !member.disabled)
          .firstOrNull;
      if (me == null) {
        _clear();
        await client.auth.signOut(scope: SignOutScope.local);
        syncError = 'This account does not have access to the family space.';
        return;
      }
      accounts = roster;
      if (!wasSignedIn) syncError = null;
      unawaited(
        _signImages(roster.map((member) => member.avatarPath).nonNulls),
      );
    } catch (_) {
      if (client?.auth.currentUser?.id == userId && me == null) {
        syncError =
            'Could not load your profile. Check your connection and sign in again.';
      }
    } finally {
      _rosterLoading = false;
      _notify();
    }
  }

  Future<void> refresh() async {
    final client = _client;
    final userId = client?.auth.currentUser?.id;
    if (_disposed || userId == null) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    final sendVersion = _sendVersion;
    final peerId = chatPeer?.id;
    final myId = me?.id;
    if (myId == null) {
      _refreshing = false;
      return;
    }
    if (!_chatLoaded) {
      chatLoading = true;
      _notify();
    }
    try {
      final base = client!.from('family_messages').select(_messageFields);
      final query = peerId == null
          ? base.isFilter('recipient_id', null)
          : base.or(
              'and(member_id.eq.$myId,recipient_id.eq.$peerId),and(member_id.eq.$peerId,recipient_id.eq.$myId)',
            );
      final rows = await query
          .order('id', ascending: false)
          .limit(100)
          .timeout(const Duration(seconds: 10));
      if (client.auth.currentUser?.id != userId || chatPeer?.id != peerId) {
        return;
      }
      _chatLoaded = true;
      final snapshot = rows.reversed.map(Message.fromJson);
      if (sendVersion == _sendVersion) {
        messages = snapshot.toList();
      } else {
        _mergeMessages(snapshot);
      }
      syncError = null;
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        syncError = 'Could not sync the conversation. Retrying…';
      }
    } finally {
      _refreshing = false;
      if (chatPeer?.id == peerId) chatLoading = false;
      _notify();
      if (_refreshAgain) {
        _refreshAgain = false;
        unawaited(refresh());
      }
    }
  }

  Future<void> loadPhotos({bool older = false}) async {
    final client = _client;
    final userId = client?.auth.currentUser?.id;
    if (_disposed || userId == null || galleryLoading) return;
    if (older && (!morePhotos || photos.isEmpty)) return;
    galleryLoading = true;
    if (photos.isEmpty || older) _notify();
    try {
      var query = client!.from('family_photos').select(_photoFields);
      if (older) query = query.lt('id', photos.last.id);
      final rows = await query
          .order('id', ascending: false)
          .limit(_pageSize)
          .timeout(const Duration(seconds: 10));
      if (client.auth.currentUser?.id != userId) return;
      final incoming = rows.map(FamilyPhoto.fromJson).toList();
      if (older || photos.length <= _pageSize) {
        morePhotos = rows.length == _pageSize;
      }
      final byId = {
        for (final photo in photos) photo.id: photo,
        for (final photo in incoming) photo.id: photo,
      };
      photos = byId.values.toList()..sort((a, b) => b.id.compareTo(a.id));
      galleryError = null;
      _notify();
      await _signImages(photos.map((photo) => photo.path));
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        galleryError = 'Could not load photos. Try again.';
      }
    } finally {
      galleryLoading = false;
      _notify();
    }
  }

  Future<void> _signImages(Iterable<String> paths) async {
    final userId = _client?.auth.currentUser?.id;
    if (userId == null) return;
    final now = DateTime.now();
    final missing = paths
        .toSet()
        .where((path) => !(_imageLinks[path]?.expires.isAfter(now) ?? false))
        .toList();
    if (missing.isEmpty) return;
    try {
      final results = await _bucket
          .createSignedUrlsResult(missing, 900)
          .timeout(const Duration(seconds: 10));
      if (_client?.auth.currentUser?.id != userId) return;
      for (final result in results) {
        if (result case SignedUrlSuccess(:final path, :final signedUrl)) {
          _imageLinks[path] = (
            url: signedUrl,
            expires: now.add(const Duration(minutes: 12)),
          );
        }
      }
      _notify();
    } catch (_) {
      // The next sync retries image links independently of the gallery data.
    }
  }

  Future<void> uploadPhoto(Uint8List bytes, {required bool avatar}) async {
    final member = me;
    final userId = member?.userId;
    if (member == null || userId == null) return;
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      throw const ApiFailure('Choose a photo smaller than 12 MB.');
    }
    final (extension, contentType) = switch (bytes) {
      [0xff, 0xd8, ...] => ('jpg', 'image/jpeg'),
      [0x89, 0x50, 0x4e, 0x47, ...] => ('png', 'image/png'),
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => (
        'webp',
        'image/webp',
      ),
      _ => throw const ApiFailure('Choose a JPEG, PNG, or WebP photo.'),
    };
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final folder = avatar ? 'avatars' : 'gallery';
    final path = '$userId/$folder/$id.$extension';
    var uploaded = false;
    try {
      await _bucket.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType, cacheControl: '900'),
      );
      uploaded = true;
      if (avatar) {
        final row = await _client!
            .from('family_members')
            .update({'avatar_path': path})
            .eq('user_id', userId)
            .select(_memberFields)
            .single();
        uploaded = false;
        if (_client?.auth.currentUser?.id == userId) {
          final updated = Member.fromJson(row);
          me = updated;
          accounts = [
            for (final entry in accounts)
              entry.id == updated.id ? updated : entry,
          ];
          final previous = member.avatarPath;
          if (previous != null) unawaited(_removeImage(previous));
        }
      } else {
        final row = await _client!
            .from('family_photos')
            .insert({'member_id': member.id, 'object_path': path})
            .select(_photoFields)
            .single();
        uploaded = false;
        if (_client?.auth.currentUser?.id == userId) {
          final photo = FamilyPhoto.fromJson(row);
          photos = [photo, ...photos.where((entry) => entry.id != photo.id)];
        }
      }
      await _signImages([path]);
      _notify();
    } on PostgrestException {
      if (uploaded && _client?.auth.currentUser?.id == userId) {
        unawaited(_removeImage(path));
      }
      throw const ApiFailure('Could not save the photo. Try again.');
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm the upload. Check the photos before retrying.',
      );
    }
  }

  Future<void> _removeImage(String path) async {
    try {
      await _bucket.remove([path]);
    } catch (_) {
      // A failed cleanup must not undo a saved photo or avatar.
    }
  }

  void _mergeMessages(Iterable<Message> incoming) {
    final byId = {
      for (final message in [...messages, ...incoming]) message.id: message,
    };
    final ordered = byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    messages = ordered.length > 100
        ? ordered.sublist(ordered.length - 100)
        : ordered;
  }

  Future<void> send(String body) async {
    final author = me;
    if (author == null) return;
    final peerId = chatPeer?.id;
    try {
      final message = Message.fromJson(
        await _client!
            .from('family_messages')
            .insert({
              'member_id': author.id,
              'body': body,
              'recipient_id': peerId,
            })
            .select(_messageFields)
            .single()
            .timeout(const Duration(seconds: 12)),
      );
      if (me?.id != author.id || chatPeer?.id != peerId) return;
      _sendVersion++;
      _mergeMessages([message]);
      _notify();
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm the message was sent. Check the conversation before retrying.',
      );
    }
  }

  Future<void> signOut() async {
    try {
      try {
        await disableDevicePush();
      } catch (_) {
        if (browserPushSupported) {
          // Unsubscribe locally if the server could not be reached.
          unawaited(unsubscribeFromBrowserPush().catchError((Object _) {}));
        }
      }
      await _client?.auth.signOut(scope: SignOutScope.local);
      _clear();
    } catch (_) {
      throw const ApiFailure('Could not sign out. Try again.');
    }
  }

  void _clear() {
    _timer?.cancel();
    _timer = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(_client!.removeChannel(channel));
    me = null;
    _androidRegisteredToken = null;
    messages = [];
    accounts = [];
    activity = {};
    activityReady = false;
    activityError = false;
    chatPeer = null;
    welcoming = false;
    welcomeNotice = null;
    showAlerts = true;
    photos = [];
    morePhotos = false;
    _chatOpened = false;
    _chatLoaded = false;
    galleryError = null;
    _imageLinks.clear();
    syncError = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authChanges?.cancel();
    _clear();
    super.dispose();
  }
}

String calendarDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
