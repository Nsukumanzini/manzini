import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'offline_media.dart' as offline_media;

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
    this.birthday,
  });
  Member.fromJson(Json json)
    : this(
        json['id'] as int,
        json['name'] as String,
        userId: json['user_id'] as String,
        canInvite: json['can_invite'] as bool,
        avatarPath: json['avatar_path'] as String?,
        disabled: json['disabled_at'] != null,
        birthday: _sharedBirthday(json['family_birthdays']),
      );

  final int id;
  final String name;
  final String? userId;
  final bool canInvite;
  final String? avatarPath;
  final bool disabled;
  final DateTime? birthday;

  static DateTime? _sharedBirthday(Object? data) {
    if (data is! Map) return null;
    final month = data['birth_month'];
    final day = data['birth_day'];
    if (month is! int || day is! int) return null;
    return DateTime(2000, month, day);
  }
}

class FamilyPhoto {
  FamilyPhoto.fromJson(Json json)
    : id = json['id'] as int,
      path = json['object_path'] as String,
      memberId = json['member_id'] as int? ?? 0,
      caption = json['caption'] as String? ?? '',
      extraPaths = (json['extra_paths'] as List? ?? const []).cast<String>(),
      commentCount = json['comment_count'] as int? ?? 0,
      author = (json['family_members'] as Json)['name'] as String,
      reactions = (json['family_photo_reactions'] as List? ?? const [])
          .map((row) => (row as Json)['member_id'] as int)
          .toSet(),
      createdAt = DateTime.parse(json['created_at'] as String);

  final int id;
  final String path;
  final int memberId;
  final String caption;
  final List<String> extraPaths;
  final int commentCount;
  List<String> get paths => [path, ...extraPaths];
  final String author;
  final DateTime createdAt;
  final Set<int> reactions;

  FamilyPhoto withReactions(Set<int> next) => FamilyPhoto.fromJson({
    'id': id,
    'object_path': path,
    'member_id': memberId,
    'caption': caption,
    'extra_paths': extraPaths,
    'comment_count': commentCount,
    'created_at': createdAt.toIso8601String(),
    'family_members': {'name': author},
    'family_photo_reactions': [
      for (final member in next) {'member_id': member},
    ],
  });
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

class ChatAttachment {
  const ChatAttachment({
    required this.path,
    required this.name,
    required this.kind,
    required this.size,
  });

  ChatAttachment.fromJson(Json row)
    : path = row['path'] as String,
      name = row['name'] as String,
      kind = row['kind'] as String,
      size = row['size'] as int;
  final String path;
  final String name;
  final String kind;
  final int size;
}

class UploadAttachment {
  const UploadAttachment(this.name, this.bytes, this.kind, this.contentType);
  final String name;
  final Uint8List bytes;
  final String kind;
  final String contentType;
}

class FamilyNotice {
  FamilyNotice.fromJson(Json row)
    : id = row['id'] as int,
      organizerId = row['organizer_id'] as int,
      targetId = row['target_id'] as int?,
      title = row['title'] as String,
      body = row['body'] as String,
      persistent = row['persistent'] as bool,
      viewed = (row['family_notice_views'] as List? ?? []).isNotEmpty;
  final int id;
  final int organizerId;
  final int? targetId;
  final String title;
  final String body;
  final bool persistent;
  final bool viewed;
}

class Message {
  const Message(
    this.id,
    this.memberId,
    this.author,
    this.body,
    this.sentAt, [
    this.attachment,
    this.pending = false,
  ]);

  Message.fromJson(Json json)
    : this(
        json['id'] as int,
        json['member_id'] as int,
        (json['family_members'] as Json)['name'] as String,
        json['body'] as String,
        DateTime.parse(json['sent_at'] as String),
        json['attachment'] == null
            ? null
            : ChatAttachment.fromJson(json['attachment'] as Json),
      );

  final int id;
  final int memberId;
  final String author;
  final String body;
  final DateTime sentAt;
  final ChatAttachment? attachment;
  final bool pending;
}

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.accountDisabled = false});
  final bool accountDisabled;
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
      'id, member_id, body, sent_at, attachment, family_members!inner(name)';
  static const _memberFields =
      'id, user_id, name, can_invite, avatar_path, disabled_at, family_birthdays(birth_month,birth_day)';
  static const _photoFields =
      'id, member_id, object_path, caption, extra_paths, comment_count, created_at, family_members!family_photos_member_id_fkey!inner(name), family_photo_reactions(member_id)';
  static const _pageSize = 30;

  SupabaseClient? _client;
  StreamSubscription<AuthState>? _authChanges;
  RealtimeChannel? _channel;
  Timer? _timer;
  int _sendVersion = 0;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _offlineLibrarySyncing = false;
  bool _offlineLibraryComplete = false;
  String? _offlineLibraryOwner;
  bool _disposed = false;
  bool ready = false;
  bool offline = false;
  String? syncError;
  Member? me;
  List<Member> accounts = [];
  List<Member> get members =>
      accounts.where((member) => !member.disabled).toList();
  Member? chatPeer;
  bool welcoming = false;
  String? welcomeNotice;
  String? accessNotice;
  List<FamilyNotice> notices = [];
  bool _noticesLoading = false;
  bool _noticesAgain = false;
  bool _photosAgain = false;
  bool _memorialAgain = false;
  int _memorialRevision = 0;
  bool _loadingMemorial = false;
  bool _memorialLoaded = false;
  bool get memorialLoading => _loadingMemorial && !_memorialLoaded;
  String? memorialError;
  List<String> memorialPaths = const [];
  final _deletedPhotos = <int>{};
  int get updatesUnread => unread('updates');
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
  int reportsRevision = 0;
  int get galleryUnread => unread('gallery') + unread('comments');
  int get chatUnread => activity.entries
      .where(
        (entry) => entry.key == 'family' || entry.key.startsWith('direct:'),
      )
      .fold(0, (total, entry) => total + entry.value.count);
  int get unreadTotal => chatUnread + galleryUnread + updatesUnread;

  void finishWelcome() {
    welcoming = false;
    welcomeNotice = null;
    _notify();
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
    if (!saved || me?.userId != owner) {
      throw const ApiFailure('Could not register this device. Try again.');
    }
    _androidRegisteredToken = token;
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
  StorageFileApi get _memorialBucket =>
      _client!.storage.from('family-memorial');

  bool get configured => _url.isNotEmpty && _publishableKey.isNotEmpty;

  String _offlineKey(String collection, [String scope = '']) {
    final user = _client?.auth.currentUser?.id;
    return 'manzini-offline-v1:${user ?? 'signed-out'}:$collection:$scope';
  }

  Future<void> _saveOffline(
    String collection,
    Object value, [
    String scope = '',
  ]) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _offlineKey(collection, scope),
        jsonEncode(value),
      );
    } catch (_) {
      // Keep a failed local cache write from breaking a successful network sync.
    }
  }

  String offlineImageKey(String path, {bool memorial = false}) {
    final user = _client?.auth.currentUser?.id ?? 'signed-out';
    return '$user:${memorial ? 'family-memorial' : 'family-photos'}:$path';
  }

  Future<Uint8List?> readOfflineImage(String path, {bool memorial = false}) =>
      offline_media.readOfflineMedia(offlineImageKey(path, memorial: memorial));

  String _outboxKey() => _offlineKey('outbox');

  Future<List<Json>> _readOutbox() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final value = preferences.getString(_outboxKey());
      if (value == null) return [];
      return (jsonDecode(value) as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _queueChange(Json change) async {
    final preferences = await SharedPreferences.getInstance();
    final queue = await _readOutbox();
    queue.add(change);
    await preferences.setString(_outboxKey(), jsonEncode(queue));
    offline = true;
    syncError = 'Saved on this device. It will sync when you reconnect.';
    _notify();
  }

  Future<void> _flushOutbox() async {
    final userId = _client?.auth.currentUser?.id;
    final member = me;
    if (userId == null || member == null) return;
    final preferences = await SharedPreferences.getInstance();
    final queue = await _readOutbox();
    if (queue.isEmpty) return;
    final remaining = <Json>[];
    for (final change in queue) {
      try {
        if (change['user_id'] != userId) continue;
        switch (change['type']) {
          case 'message':
            await _client!
                .from('family_messages')
                .insert({
                  'member_id': member.id,
                  'body': change['body'],
                  'recipient_id': change['recipient_id'],
                  'client_id': change['client_id'],
                })
                .timeout(const Duration(seconds: 12));
            break;
          case 'message_attachment':
            final mediaKey = change['media_key'] as String;
            final bytes = await offline_media.readOfflineMedia(mediaKey);
            if (bytes == null)
              throw StateError('Queued attachment is missing.');
            await _chatBucket
                .uploadBinary(
                  change['path'] as String,
                  bytes,
                  fileOptions: FileOptions(
                    contentType: change['content_type'] as String,
                    upsert: true,
                  ),
                )
                .timeout(const Duration(seconds: 60));
            await _client!
                .from('family_messages')
                .insert({
                  'member_id': member.id,
                  'body': change['body'],
                  'recipient_id': change['recipient_id'],
                  'client_id': change['client_id'],
                  'attachment': {
                    'path': change['path'],
                    'name': change['name'],
                    'kind': change['kind'],
                    'size': change['size'],
                  },
                })
                .timeout(const Duration(seconds: 12));
            await offline_media.saveOfflineMedia(
              _attachmentCacheKey(change['path'] as String),
              bytes,
            );
            await offline_media.deleteOfflineMedia(mediaKey);
            break;
          case 'comment':
            await _client!
                .from('family_photo_comments')
                .insert({
                  'photo_id': change['photo_id'],
                  'member_id': member.id,
                  'body': change['body'],
                  'client_id': change['client_id'],
                })
                .timeout(const Duration(seconds: 12));
            break;
          case 'event':
            await _client!
                .from('family_events')
                .insert({
                  'member_id': member.id,
                  'event_day': change['event_day'],
                  'title': change['title'],
                  'client_id': change['client_id'],
                })
                .timeout(const Duration(seconds: 12));
            break;
          case 'event_delete':
            await _client!
                .from('family_events')
                .delete()
                .eq('id', change['event_id'])
                .timeout(const Duration(seconds: 12));
            break;
          case 'reaction':
            final table = _client!.from('family_photo_reactions');
            if (change['liked'] == true) {
              await table
                  .upsert({
                    'photo_id': change['photo_id'],
                    'member_id': member.id,
                  }, ignoreDuplicates: true)
                  .timeout(const Duration(seconds: 12));
            } else {
              await table
                  .delete()
                  .eq('photo_id', change['photo_id'])
                  .eq('member_id', member.id)
                  .timeout(const Duration(seconds: 12));
            }
            break;
          case 'post':
            final paths = (change['paths'] as List).cast<String>();
            final contentTypes = (change['content_types'] as List)
                .cast<String>();
            for (var i = 0; i < paths.length; i++) {
              final bytes = await offline_media.readOfflineMedia(
                '${change['media_key']}:$i',
              );
              if (bytes == null) throw StateError('Queued photo is missing.');
              await _bucket
                  .uploadBinary(
                    paths[i],
                    bytes,
                    fileOptions: FileOptions(
                      contentType: contentTypes[i],
                      cacheControl: '900',
                      upsert: true,
                    ),
                  )
                  .timeout(const Duration(seconds: 60));
            }
            await _client!
                .from('family_photos')
                .insert({
                  'member_id': member.id,
                  'object_path': paths.first,
                  'extra_paths': paths.skip(1).toList(),
                  'caption': change['caption'],
                  'client_id': change['client_id'],
                })
                .timeout(const Duration(seconds: 12));
            for (var i = 0; i < paths.length; i++) {
              await offline_media.deleteOfflineMedia(
                '${change['media_key']}:$i',
              );
            }
            break;
          default:
            continue;
        }
      } catch (error) {
        // A duplicate client id means the previous attempt reached the server.
        if (error is! PostgrestException || error.code != '23505') {
          remaining.add(change);
        }
      }
    }
    if (me?.userId == userId) {
      await preferences.setString(_outboxKey(), jsonEncode(remaining));
      if (remaining.isEmpty) {
        offline = false;
        syncError = null;
      } else {
        offline = true;
        syncError = 'Some saved changes are waiting to sync.';
      }
    }
  }

  String _newClientId() {
    final hex = _newObjectId();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-4${hex.substring(13, 16)}-a${hex.substring(17, 20)}-${hex.substring(20, 32)}';
  }

  bool _canQueueOffline(Object error) {
    if (error is PostgrestException) return false;
    if (error is StorageException) {
      final status = int.tryParse(error.statusCode ?? '');
      return status == null ||
          status == 0 ||
          status == 408 ||
          status == 429 ||
          status >= 500;
    }
    return true;
  }

  Future<List<Json>?> _readOffline(
    String collection, [
    String scope = '',
  ]) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(_offlineKey(collection, scope));
      if (saved == null) return null;
      final decoded = jsonDecode(saved);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return null;
    }
  }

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
    accessNotice = null;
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
        accountDisabled:
            details is Map && details['code'] == 'account_disabled',
      );
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure('Could not reach the family space. Try again.');
    }
  }

  Future<void> _openSession() async {
    unawaited(loadPhotos());
    unawaited(loadMemorial());
    await _loadRoster();
    _watch();
    unawaited(_syncAndroidToken());
    unawaited(loadNotices());
    unawaited(loadActivity());
    unawaited(_flushOutbox());
    // The periodic sync fills the offline library after the gallery opens.
  }

  Future<void> _syncOfflineLibrary() async {
    final client = _client;
    final owner = client?.auth.currentUser?.id;
    if (client == null ||
        owner == null ||
        _offlineLibrarySyncing ||
        (_offlineLibraryComplete && _offlineLibraryOwner == owner)) {
      return;
    }
    _offlineLibrarySyncing = true;
    final saved = <Json>[];
    int? before;
    try {
      while (client.auth.currentUser?.id == owner) {
        var query = client.from('family_photos').select(_photoFields);
        if (before != null) query = query.lt('id', before);
        final rows = await query
            .order('id', ascending: false)
            .limit(100)
            .timeout(const Duration(seconds: 20));
        if (rows.isEmpty) break;
        saved.addAll(rows.cast<Json>());
        final page = rows.map(FamilyPhoto.fromJson).toList();
        await _signImages(page.expand((photo) => photo.paths));
        before = rows.last['id'] as int;
        if (rows.length < 100) break;
      }
      int? messageBefore;
      while (client.auth.currentUser?.id == owner) {
        var query = client
            .from('family_messages')
            .select('id, attachment')
            .not('attachment', 'is', null);
        if (messageBefore != null) {
          query = query.lt('id', messageBefore);
        }
        final rows = await query
            .order('id', ascending: false)
            .limit(100)
            .timeout(const Duration(seconds: 20));
        if (rows.isEmpty) break;
        await _cacheOfflineAttachments(rows.cast<Json>());
        messageBefore = rows.last['id'] as int;
        if (rows.length < 100) break;
      }
      if (client.auth.currentUser?.id == owner) {
        await _saveOffline('gallery_all', saved);
        _offlineLibraryOwner = owner;
        _offlineLibraryComplete = true;
      }
    } catch (_) {
      // Keep the last complete local snapshot. The foreground sync retries.
    } finally {
      _offlineLibrarySyncing = false;
    }
  }

  Future<void> _cacheOfflineAttachments(Iterable<Json> rows) async {
    final owner = _client?.auth.currentUser?.id;
    if (owner == null) return;
    for (final row in rows) {
      final attachment = row['attachment'];
      if (attachment is! Map || attachment['kind'] != 'image') continue;
      final path = attachment['path'] as String?;
      if (path == null || _client?.auth.currentUser?.id != owner) continue;
      final key = _attachmentCacheKey(path);
      if (await offline_media.readOfflineMedia(key) != null) continue;
      try {
        final bytes = await _chatBucket
            .download(path)
            .timeout(const Duration(seconds: 45));
        if (_client?.auth.currentUser?.id != owner) return;
        await offline_media.saveOfflineMedia(key, bytes);
      } catch (_) {
        // Retry the media download on the next offline-library sync.
      }
    }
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
          callback: (change) {
            if (_chatOpened) unawaited(refresh());
            unawaited(_cacheOfflineAttachments([change.newRecord]));
            unawaited(loadActivity());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_photos',
          callback: (change) {
            _offlineLibraryComplete = false;
            final removed = change.oldRecord['id'];
            if (change.eventType == PostgresChangeEvent.delete &&
                removed is int) {
              _deletedPhotos.add(removed);
              photos = photos.where((photo) => photo.id != removed).toList();
              _notify();
            }
            unawaited(loadPhotos());
            unawaited(loadActivity());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_memorial_photos',
          callback: (_) => unawaited(loadMemorial()),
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
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_birthdays',
          callback: (_) {
            calendarRevision++;
            _notify();
            unawaited(_loadRoster());
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_notices',
          callback: (_) => unawaited(loadNotices()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'family_updates',
          callback: (_) => unawaited(loadActivity()),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'family_post_reports',
          callback: (_) {
            reportsRevision++;
            _notify();
          },
        )
        .subscribe();
    _timer = Timer.periodic(const Duration(seconds: 18), (_) {
      unawaited(_flushOutbox());
      unawaited(_syncOfflineLibrary());
      unawaited(loadNotices());
      unawaited(_loadRoster());
      unawaited(loadPhotos());
      unawaited(loadMemorial());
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

  Future<({String title, String body})?> activityPreview(
    String stream,
    int entry,
  ) async {
    final client = _client;
    final owner = me?.userId;
    if (client == null || owner == null) return null;
    try {
      final row = await client
          .rpc<Json?>(
            'family_activity_preview',
            params: {'stream': stream, 'entry': entry},
          )
          .timeout(const Duration(seconds: 5));
      if (row == null || me?.userId != owner) return null;
      return (title: row['title'] as String, body: row['body'] as String);
    } catch (_) {
      return null;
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

  Future<List<Json>> events(DateTime date) async {
    final start = calendarDate(DateTime(date.year, date.month));
    try {
      final results = await Future.wait<List<Json>>([
        _client!
            .from('family_events')
            .select()
            .gte('event_day', start)
            .lt('event_day', calendarDate(DateTime(date.year, date.month + 1)))
            .order('event_day')
            .order('id')
            .timeout(const Duration(seconds: 8)),
        _client!
            .rpc<List<dynamic>>(
              'family_birthdays_in_month',
              params: {'month_start': start},
            )
            .timeout(const Duration(seconds: 8))
            .then((rows) => rows.cast<Json>()),
      ]);
      final combined = [...results[0], ...results[1]]
        ..sort(
          (a, b) =>
              (a['event_day'] as String).compareTo(b['event_day'] as String),
        );
      unawaited(_saveOffline('events', combined, start));
      return combined;
    } catch (_) {
      final cached = await _readOffline('events', start);
      if (cached != null) {
        offline = true;
        return cached;
      }
      rethrow;
    }
  }

  Future<void> loadNotices() async {
    final member = me?.id;
    if (member == null || _disposed) return;
    if (_noticesLoading) {
      _noticesAgain = true;
      return;
    }
    _noticesLoading = true;
    try {
      final matches = await _client!
          .from('family_notices')
          .select(
            'id, organizer_id, target_id, title, body, persistent, family_notice_views(member_id)',
          )
          .order('id', ascending: false)
          .limit(100)
          .timeout(const Duration(seconds: 8));
      if (me?.id == member) {
        notices = matches.map(FamilyNotice.fromJson).toList();
        unawaited(_saveOffline('notices', matches));
        offline = false;
        _notify();
      }
    } catch (_) {
      final cached = await _readOffline('notices');
      if (me?.id == member && cached != null) {
        notices = cached.map(FamilyNotice.fromJson).toList();
        offline = true;
        _notify();
      }
    } finally {
      _noticesLoading = false;
      if (_noticesAgain) {
        _noticesAgain = false;
        unawaited(loadNotices());
      }
    }
  }

  Future<bool> markNoticeViewed(int id) async {
    final rows = await _client!
        .from('family_notice_views')
        .upsert({'notice_id': id, 'member_id': me!.id}, ignoreDuplicates: true)
        .select('notice_id')
        .timeout(const Duration(seconds: 8));
    unawaited(loadNotices());
    return rows.isNotEmpty;
  }

  Future<void> sendNotice(
    String title,
    String body, {
    int? target,
    required bool persistent,
  }) async {
    await _client!
        .from('family_notices')
        .insert({
          'organizer_id': me!.id,
          'target_id': target,
          'title': title,
          'body': body,
          'persistent': persistent,
        })
        .timeout(const Duration(seconds: 8));
    await loadNotices();
  }

  Future<void> withdrawNotice(int id) async {
    await _client!
        .from('family_notices')
        .delete()
        .eq('id', id)
        .timeout(const Duration(seconds: 8));
    await loadNotices();
  }

  Future<List<Json>> recentUpdates() => _client!
      .from('family_updates')
      .select()
      .order('id', ascending: false)
      .limit(100)
      .timeout(const Duration(seconds: 8));

  Future<List<Json>> postReports() => _client!
      .from('family_post_reports')
      .select(
        'id, photo_id, reason, created_at, family_members!family_post_reports_member_id_fkey(name)',
      )
      .order('id', ascending: false)
      .limit(100)
      .timeout(const Duration(seconds: 8));

  Future<void> resolveReport(int id) async {
    await _client!
        .from('family_post_reports')
        .delete()
        .eq('id', id)
        .timeout(const Duration(seconds: 8));
  }

  Future<void> reportPost(FamilyPhoto photo, String reason) async {
    try {
      await _client!
          .from('family_post_reports')
          .insert({'photo_id': photo.id, 'member_id': me!.id, 'reason': reason})
          .timeout(const Duration(seconds: 8));
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw const ApiFailure('You already reported this post.');
      }
      throw const ApiFailure('Could not report this post. Try again.');
    }
  }

  Future<void> addEvent(DateTime day, String title) async {
    final member = me;
    if (member == null) return;
    final clientId = _newClientId();
    try {
      await _client!
          .from('family_events')
          .insert({
            'member_id': member.id,
            'event_day': calendarDate(day),
            'title': title,
            'client_id': clientId,
          })
          .timeout(const Duration(seconds: 8));
    } on PostgrestException {
      rethrow;
    } catch (_) {
      await _queueChange({
        'type': 'event',
        'user_id': member.userId,
        'client_id': clientId,
        'event_day': calendarDate(day),
        'title': title,
      });
    }
  }

  Future<void> removeEvent(int id) async {
    try {
      await _client!
          .from('family_events')
          .delete()
          .eq('id', id)
          .timeout(const Duration(seconds: 8));
    } on PostgrestException {
      rethrow;
    } catch (_) {
      await _queueChange({
        'type': 'event_delete',
        'user_id': me?.userId,
        'event_id': id,
      });
    }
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
    await _signImages(photo.paths);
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
    final member = me;
    if (member == null) return;
    final clientId = _newClientId();
    try {
      await _client!
          .from('family_photo_comments')
          .insert({
            'photo_id': photoId,
            'member_id': member.id,
            'body': body,
            'client_id': clientId,
          })
          .timeout(const Duration(seconds: 8));
    } on PostgrestException {
      rethrow;
    } catch (_) {
      await _queueChange({
        'type': 'comment',
        'user_id': member.userId,
        'client_id': clientId,
        'photo_id': photoId,
        'body': body,
      });
    }
  }

  Future<void> reactToPhoto(FamilyPhoto photo) async {
    final member = me!.id;
    final liked = !photo.reactions.contains(member);
    try {
      final table = _client!.from('family_photo_reactions');
      if (!liked) {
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
      await _queueChange({
        'type': 'reaction',
        'user_id': me?.userId,
        'photo_id': photo.id,
        'liked': liked,
      });
      final next = {...photo.reactions};
      if (liked) {
        next.add(member);
      } else {
        next.remove(member);
      }
      photos = [
        for (final current in photos)
          current.id == photo.id ? photo.withReactions(next) : current,
      ];
      _notify();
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
      unawaited(_saveOffline('roster', rows));
      final roster = rows.map(Member.fromJson).toList();
      final wasSignedIn = me != null;
      me = roster
          .where((member) => member.userId == userId && !member.disabled)
          .firstOrNull;
      if (me == null) {
        String? restriction;
        try {
          restriction = await client
              .rpc<String?>('family_own_ban_message')
              .timeout(const Duration(seconds: 5));
        } catch (_) {}
        _clear();
        await client.auth.signOut(scope: SignOutScope.local);
        accessNotice = restriction;
        syncError =
            restriction ??
            'This account does not have access to the family space.';
        return;
      }
      accounts = roster;
      if (!wasSignedIn) syncError = null;
      unawaited(
        _signImages(roster.map((member) => member.avatarPath).nonNulls),
      );
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        final cached = await _readOffline('roster');
        if (cached != null) {
          accounts = cached.map(Member.fromJson).toList();
          me = accounts
              .where((member) => member.userId == userId && !member.disabled)
              .firstOrNull;
          offline = true;
        }
        if (me == null) {
          syncError = 'Connect to the internet once to load your family space.';
        }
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
      offline = false;
      unawaited(_flushOutbox());
      unawaited(_saveOffline('messages', rows, chatStream));
      final snapshot = rows.reversed.map(Message.fromJson);
      if (sendVersion == _sendVersion) {
        messages = snapshot.toList();
      } else {
        _mergeMessages(snapshot);
      }
      syncError = null;
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        final cached = await _readOffline('messages', chatStream);
        messages = cached?.reversed.map(Message.fromJson).toList() ?? [];
        final pending = await _readOutbox();
        for (final item in pending.where(
          (row) =>
              (row['type'] == 'message' ||
                  row['type'] == 'message_attachment') &&
              row['chat_stream'] == chatStream,
        )) {
          messages.add(
            Message(
              -item['client_id'].toString().hashCode.abs(),
              me?.id ?? 0,
              me?.name ?? 'You',
              item['body'] as String,
              DateTime.tryParse(item['created_at'] as String? ?? '') ??
                  DateTime.now(),
              item['type'] == 'message_attachment'
                  ? ChatAttachment(
                      path: item['path'] as String,
                      name: item['name'] as String,
                      kind: item['kind'] as String,
                      size: item['size'] as int,
                    )
                  : null,
              true,
            ),
          );
        }
        if (cached != null || messages.isNotEmpty) {
          _chatLoaded = true;
          offline = true;
          syncError = 'Offline. Showing saved messages.';
        } else {
          syncError = 'Could not sync the conversation. Retrying…';
        }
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
    if (_disposed || userId == null) return;
    if (galleryLoading) {
      if (!older) _photosAgain = true;
      return;
    }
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
      unawaited(_saveOffline('gallery', rows));
      final incoming = rows
          .map(FamilyPhoto.fromJson)
          .where((photo) => !_deletedPhotos.contains(photo.id))
          .toList();
      if (older || photos.length <= _pageSize) {
        morePhotos = rows.length == _pageSize;
      }
      final byId = {
        for (final photo in photos)
          if (older ||
              (incoming.isNotEmpty &&
                  photo.id < incoming.last.id &&
                  rows.length == _pageSize))
            photo.id: photo,
        for (final photo in incoming) photo.id: photo,
      };
      photos = byId.values.toList()..sort((a, b) => b.id.compareTo(a.id));
      galleryError = null;
      _notify();
      await _signImages(photos.expand((photo) => photo.paths));
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        final cached = await _readOffline('gallery');
        if (cached != null) {
          final fullCache = await _readOffline('gallery_all');
          photos = (fullCache ?? cached).map(FamilyPhoto.fromJson).toList();
          morePhotos = false;
          offline = true;
          galleryError = null;
        } else {
          galleryError = 'Could not load photos. Try again.';
        }
      }
    } finally {
      galleryLoading = false;
      _notify();
      if (_photosAgain) {
        _photosAgain = false;
        unawaited(loadPhotos());
      }
    }
  }

  bool memorialSongPaused = false;

  Future<Uint8List> loadMemorialSong() async {
    final client = _client;
    final userId = me?.userId;
    if (client == null || userId == null) {
      throw const ApiFailure('Sign in to listen to the memorial song.');
    }
    final cacheKey = '$userId:memorial-song:v1';
    final saved = await offline_media.readOfflineMedia(cacheKey);
    if (me?.userId != userId) throw StateError('The account changed.');
    if (saved != null) return saved;

    final row = await client
        .from('family_memorial_song')
        .select('recording_base64')
        .eq('id', 1)
        .single()
        .timeout(const Duration(seconds: 20));
    final bytes = base64Decode(row['recording_base64'] as String);
    if (me?.userId != userId) throw StateError('The account changed.');
    unawaited(
      offline_media.saveOfflineMedia(cacheKey, bytes).catchError((Object _) {}),
    );
    return bytes;
  }

  Future<void> loadMemorial() async {
    final client = _client;
    final userId = client?.auth.currentUser?.id;
    if (_disposed || client == null || userId == null) return;
    if (_loadingMemorial) {
      _memorialAgain = true;
      return;
    }
    final revision = _memorialRevision;
    _loadingMemorial = true;
    if (memorialLoading) _notify();
    try {
      final rows = await client
          .from('family_memorial_photos')
          .select('object_path')
          .order('id')
          .timeout(const Duration(seconds: 10));
      if (client.auth.currentUser?.id != userId) return;
      final paths = rows.map((row) => row['object_path'] as String).toList();
      await _signImages(paths, bucket: _memorialBucket, memorial: true);
      if (client.auth.currentUser?.id != userId ||
          revision != _memorialRevision) {
        return;
      }
      _memorialLoaded = true;
      memorialPaths = paths;
      memorialError = paths.any((path) => imageUrl(path) == null)
          ? 'Some memorial photos could not be loaded.'
          : null;
    } catch (_) {
      if (client.auth.currentUser?.id == userId) {
        memorialError = 'Could not load the memorial photos.';
      }
    } finally {
      _loadingMemorial = false;
      _notify();
      if (_memorialAgain) {
        _memorialAgain = false;
        unawaited(loadMemorial());
      }
    }
  }

  Future<void> uploadMemorialPhotos(List<Uint8List> images) async {
    final organizer = me;
    if (organizer == null || !organizer.canInvite) {
      throw const ApiFailure('Organizer access is required.');
    }
    if (images.isEmpty || images.length > 10) {
      throw const ApiFailure('Choose up to 10 photos.');
    }
    final formats = images.map(_imageFormat).toList();
    final paths = <String>[];
    var submitted = false;
    try {
      for (var i = 0; i < images.length; i++) {
        if (me?.id != organizer.id) {
          throw const ApiFailure('Sign in to finish the upload.');
        }
        final (extension, contentType) = formats[i];
        final path = '${organizer.userId}/${_newObjectId()}.$extension';
        paths.add(path);
        await _memorialBucket
            .uploadBinary(
              path,
              images[i],
              fileOptions: FileOptions(contentType: contentType),
            )
            .timeout(const Duration(seconds: 35));
      }
      if (me?.id != organizer.id) {
        throw const ApiFailure('Sign in to finish the upload.');
      }
      submitted = true;
      await _client!
          .from('family_memorial_photos')
          .insert([
            for (final path in paths)
              {'object_path': path, 'organizer_id': organizer.id},
          ])
          .timeout(const Duration(seconds: 12));
      await loadMemorial();
    } catch (error) {
      // Storage policy protects published files if an upload response is lost.
      if (me?.id == organizer.id) {
        await _removeMemorialFiles(paths);
        unawaited(loadMemorial());
      }
      if (error is ApiFailure) rethrow;
      if (error is PostgrestException && error.code == '23514') {
        throw const ApiFailure(
          'The memorial rejected the photo filename. Try choosing the photo again.',
        );
      }
      if (error is PostgrestException && error.code == '42501') {
        throw const ApiFailure(
          'Organizer access is required to add memorial photos.',
        );
      }
      if (error is StorageException && error.statusCode == '413') {
        throw const ApiFailure(
          'Choose memorial photos smaller than 12 MB each.',
        );
      }
      throw ApiFailure(
        submitted && error is! PostgrestException
            ? 'Could not confirm the upload. Check the memorial before retrying.'
            : 'Could not add the memorial photos. Try again.',
      );
    }
  }

  Future<void> deleteMemorialPhoto(String path) async {
    final organizer = me;
    if (organizer == null || !organizer.canInvite) {
      throw const ApiFailure('Organizer access is required.');
    }
    try {
      await _client!
          .from('family_memorial_photos')
          .delete()
          .eq('object_path', path)
          .select('id')
          .single()
          .timeout(const Duration(seconds: 8));
      if (me?.id != organizer.id) return;
      _memorialRevision++;
      memorialPaths = memorialPaths.where((photo) => photo != path).toList();
      _imageLinks.remove(path);
      _notify();
      unawaited(_removeMemorialFiles([path]));
      unawaited(loadMemorial());
    } catch (_) {
      unawaited(loadMemorial());
      throw const ApiFailure('Could not remove the memorial photo. Try again.');
    }
  }

  Future<void> _removeMemorialFiles(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _memorialBucket.remove(paths).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Files without a published row are private to organizers.
    }
  }

  Future<void> _signImages(
    Iterable<String> paths, {
    StorageFileApi? bucket,
    bool memorial = false,
  }) async {
    final userId = _client?.auth.currentUser?.id;
    if (userId == null) return;
    final now = DateTime.now();
    final missing = paths
        .toSet()
        .where((path) => !(_imageLinks[path]?.expires.isAfter(now) ?? false))
        .toList();
    if (missing.isEmpty) {
      unawaited(
        _cacheOfflineImages(paths, bucket ?? _bucket, memorial: memorial),
      );
      return;
    }
    try {
      final results = await (bucket ?? _bucket)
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
      unawaited(
        _cacheOfflineImages(missing, bucket ?? _bucket, memorial: memorial),
      );
    } catch (_) {
      // The next sync retries image links independently of the gallery data.
    }
  }

  Future<void> _cacheOfflineImages(
    Iterable<String> paths,
    StorageFileApi bucket, {
    bool memorial = false,
  }) async {
    final owner = _client?.auth.currentUser?.id;
    if (owner == null) return;
    for (final path in paths.toSet()) {
      if (_client?.auth.currentUser?.id != owner) return;
      final key = offlineImageKey(path, memorial: memorial);
      if (await offline_media.readOfflineMedia(key) != null) continue;
      try {
        final bytes = await bucket
            .download(path)
            .timeout(const Duration(seconds: 45));
        if (_client?.auth.currentUser?.id != owner) return;
        await offline_media.saveOfflineMedia(key, bytes);
      } catch (_) {
        // Download failures retry on the next online sync.
      }
    }
  }

  (String, String) _imageFormat(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      throw const ApiFailure('Choose photos smaller than 12 MB each.');
    }
    return switch (bytes) {
      [0xff, 0xd8, ...] => ('jpg', 'image/jpeg'),
      [0x89, 0x50, 0x4e, 0x47, ...] => ('png', 'image/png'),
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] => (
        'webp',
        'image/webp',
      ),
      _ => throw const ApiFailure('Choose JPEG, PNG, or WebP photos.'),
    };
  }

  String _newObjectId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void> uploadPost(List<Uint8List> images, String caption) async {
    final author = me;
    if (author == null) return;
    if (images.isEmpty || images.length > 10) {
      throw const ApiFailure('Choose up to 10 photos.');
    }
    final formats = images.map(_imageFormat).toList();
    final clientId = _newClientId();
    final pathId = clientId.replaceAll('-', '');
    final paths = [
      for (var i = 0; i < images.length; i++)
        '${author.userId}/gallery/$pathId$i.${formats[i].$1}',
    ];
    var submitted = false;
    try {
      for (var i = 0; i < images.length; i++) {
        if (me?.id != author.id) {
          throw const ApiFailure('Sign in to finish the post.');
        }
        final (_, contentType) = formats[i];
        final path = paths[i];
        await _bucket
            .uploadBinary(
              path,
              images[i],
              fileOptions: FileOptions(
                contentType: contentType,
                cacheControl: '900',
                upsert: true,
              ),
            )
            .timeout(const Duration(seconds: 45));
      }
      submitted = true;
      final row = await _client!
          .from('family_photos')
          .insert({
            'member_id': author.id,
            'object_path': paths.first,
            'extra_paths': paths.skip(1).toList(),
            'caption': caption,
            'client_id': clientId,
          })
          .select(_photoFields)
          .single()
          .timeout(const Duration(seconds: 12));
      if (me?.id != author.id) return;
      final post = FamilyPhoto.fromJson(row);
      photos = [post, ...photos.where((item) => item.id != post.id)];
      await _signImages(paths);
      _notify();
    } on PostgrestException {
      if (me?.id == author.id) unawaited(_removeImages(paths));
      throw const ApiFailure('Could not publish the post. Try again.');
    } catch (error) {
      if (!submitted && me?.id == author.id) {
        final mediaKey = 'outbox:$clientId';
        try {
          if (!_canQueueOffline(error)) throw error;
          for (var i = 0; i < images.length; i++) {
            await offline_media.saveOfflineMedia('$mediaKey:$i', images[i]);
          }
          await _queueChange({
            'type': 'post',
            'user_id': author.userId,
            'client_id': clientId,
            'media_key': mediaKey,
            'paths': paths,
            'content_types': formats.map((format) => format.$2).toList(),
            'caption': caption,
          });
          return;
        } catch (_) {}
        unawaited(_removeImages(paths));
      }
      throw ApiFailure(
        submitted
            ? 'Could not confirm the post. Check the feed before retrying.'
            : 'Could not upload the photos.',
      );
    }
  }

  Future<void> deletePost(FamilyPhoto photo) async {
    try {
      await _client!
          .from('family_photos')
          .delete()
          .eq('id', photo.id)
          .select('id')
          .single()
          .timeout(const Duration(seconds: 8));
      _deletedPhotos.add(photo.id);
      photos = photos.where((post) => post.id != photo.id).toList();
      _notify();
      await _removeImages(photo.paths);
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm deletion. Refresh the feed to check.',
      );
    }
  }

  Future<void> _removeImages(List<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _bucket.remove(paths);
    } catch (_) {}
  }

  Future<Uint8List> downloadFamilyImage(String path, {bool memorial = false}) =>
      (memorial ? _memorialBucket : _bucket)
          .download(path)
          .timeout(const Duration(seconds: 30));

  Future<void> uploadPhoto(Uint8List bytes, {required bool avatar}) async {
    if (!avatar) return uploadPost([bytes], '');
    final member = me;
    final userId = member?.userId;
    if (member == null || userId == null) return;
    final (extension, contentType) = _imageFormat(bytes);
    final path = '$userId/avatars/${_newObjectId()}.$extension';
    var uploaded = false;
    try {
      await _bucket.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType, cacheControl: '900'),
      );
      uploaded = true;
      final row = await _client!
          .from('family_members')
          .update({'avatar_path': path})
          .eq('user_id', userId)
          .select(_memberFields)
          .single();
      uploaded = false;
      if (_client?.auth.currentUser?.id != userId) return;
      final updated = Member.fromJson(row);
      me = updated;
      accounts = [
        for (final entry in accounts) entry.id == updated.id ? updated : entry,
      ];
      if (member.avatarPath case final previous?) {
        unawaited(_removeImage(previous));
      }
      await _signImages([path]);
      _notify();
    } on PostgrestException {
      if (uploaded && _client?.auth.currentUser?.id == userId) {
        unawaited(_removeImage(path));
      }
      throw const ApiFailure('Could not save the profile photo.');
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm the upload. Check your profile before retrying.',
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

  StorageFileApi get _chatBucket => _client!.storage.from('family-chat');
  Future<String> attachmentUrl(ChatAttachment file) => _chatBucket
      .createSignedUrl(file.path, 900)
      .timeout(const Duration(seconds: 8));
  Future<Uint8List> downloadAttachment(ChatAttachment file) =>
      _downloadAttachmentOfflineFirst(file);

  String _attachmentCacheKey(String path) =>
      '${_client?.auth.currentUser?.id ?? 'signed-out'}:family-chat:$path';

  Future<Uint8List> _downloadAttachmentOfflineFirst(ChatAttachment file) async {
    try {
      final bytes = await _chatBucket
          .download(file.path)
          .timeout(const Duration(seconds: 45));
      await offline_media.saveOfflineMedia(
        _attachmentCacheKey(file.path),
        bytes,
      );
      return bytes;
    } catch (_) {
      final bytes = await offline_media.readOfflineMedia(
        _attachmentCacheKey(file.path),
      );
      if (bytes == null) rethrow;
      return bytes;
    }
  }

  Future<void> send(String body, {UploadAttachment? file}) async {
    final author = me;
    if (author == null) return;
    if (file != null &&
        (file.bytes.isEmpty || file.bytes.length > 25 * 1024 * 1024)) {
      throw const ApiFailure('Choose a file smaller than 25 MB.');
    }
    final peerId = chatPeer?.id;
    final clientId = _newClientId();
    final path = file == null ? null : '${author.userId}/${_newObjectId()}';
    try {
      if (file != null) {
        await _chatBucket
            .uploadBinary(
              path!,
              file.bytes,
              fileOptions: FileOptions(contentType: file.contentType),
            )
            .timeout(const Duration(seconds: 90));
      }
      final message = Message.fromJson(
        await _client!
            .from('family_messages')
            .insert({
              'member_id': author.id,
              'body': body,
              'recipient_id': peerId,
              'client_id': clientId,
              if (file != null)
                'attachment': {
                  'path': path,
                  'name': file.name,
                  'kind': file.kind,
                  'size': file.bytes.length,
                },
            })
            .select(_messageFields)
            .single()
            .timeout(const Duration(seconds: 12)),
      );
      if (me?.id != author.id || chatPeer?.id != peerId) return;
      if (file != null) {
        unawaited(
          offline_media.saveOfflineMedia(
            _attachmentCacheKey(path!),
            file.bytes,
          ),
        );
      }
      _sendVersion++;
      _mergeMessages([message]);
      _notify();
    } on PostgrestException {
      if (path != null && me?.id == author.id) {
        try {
          await _chatBucket.remove([path]);
        } catch (_) {}
      }
      throw const ApiFailure('Could not send the message.');
    } catch (error) {
      if (me?.id == author.id) {
        if (!_canQueueOffline(error)) {
          throw const ApiFailure('Could not send the message.');
        }
        if (file != null) {
          final mediaKey = 'outbox:chat:$clientId';
          try {
            await offline_media.saveOfflineMedia(mediaKey, file.bytes);
            await _queueChange({
              'type': 'message_attachment',
              'user_id': author.userId,
              'client_id': clientId,
              'recipient_id': peerId,
              'chat_stream': peerId == null ? 'family' : 'direct:$peerId',
              'created_at': DateTime.now().toIso8601String(),
              'body': body,
              'path': path,
              'media_key': mediaKey,
              'name': file.name,
              'kind': file.kind,
              'size': file.bytes.length,
              'content_type': file.contentType,
            });
            _sendVersion++;
            _mergeMessages([
              Message(
                -clientId.hashCode.abs(),
                author.id,
                author.name,
                body,
                DateTime.now(),
                ChatAttachment(
                  path: path!,
                  name: file.name,
                  kind: file.kind,
                  size: file.bytes.length,
                ),
                true,
              ),
            ]);
            _notify();
            return;
          } catch (_) {}
        } else {
          await _queueChange({
            'type': 'message',
            'user_id': author.userId,
            'client_id': clientId,
            'recipient_id': peerId,
            'body': body,
            'chat_stream': peerId == null ? 'family' : 'direct:$peerId',
            'created_at': DateTime.now().toIso8601String(),
          });
          _sendVersion++;
          _mergeMessages([
            Message(
              -clientId.hashCode.abs(),
              author.id,
              author.name,
              body,
              DateTime.now(),
              null,
              true,
            ),
          ]);
          _notify();
          return;
        }
      }
      throw const ApiFailure(
        'Could not confirm the message. Check the conversation before retrying.',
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
    memorialSongPaused = false;
    _androidRegisteredToken = null;
    messages = [];
    accounts = [];
    activity = {};
    activityReady = false;
    activityError = false;
    chatPeer = null;
    welcoming = false;
    welcomeNotice = null;
    photos = [];
    notices = [];
    _deletedPhotos.clear();
    morePhotos = false;
    _chatOpened = false;
    _chatLoaded = false;
    galleryError = null;
    memorialPaths = const [];
    memorialError = null;
    _memorialAgain = false;
    _memorialLoaded = false;
    _memorialRevision++;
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
