import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Json = Map<String, dynamic>;

class Member {
  const Member(
    this.id,
    this.name, {
    this.userId,
    this.canInvite = false,
    this.avatarPath,
  });
  Member.fromJson(Json json)
    : this(
        json['id'] as int,
        json['name'] as String,
        userId: json['user_id'] as String,
        canInvite: json['can_invite'] as bool,
        avatarPath: json['avatar_path'] as String?,
      );

  final int id;
  final String name;
  final String? userId;
  final bool canInvite;
  final String? avatarPath;
}

class FamilyPhoto {
  FamilyPhoto.fromJson(Json json)
    : id = json['id'] as int,
      path = json['object_path'] as String,
      author = (json['family_members'] as Json)['name'] as String,
      createdAt = DateTime.parse(json['created_at'] as String);

  final int id;
  final String path;
  final String author;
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
  static const _demoMembers = [
    Member(1, 'Nandi'),
    Member(2, 'Sibusiso'),
    Member(3, 'Amahle'),
    Member(4, 'Lwazi'),
  ];

  static const _memberFields = 'id, user_id, name, can_invite, avatar_path';
  static const _photoFields =
      'id, object_path, created_at, family_members!inner(name)';
  static const _pageSize = 30;

  SupabaseClient? _client;
  StreamSubscription<AuthState>? _authChanges;
  RealtimeChannel? _channel;
  Timer? _timer;
  int _sendVersion = 0;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _disposed = false;
  bool demo = false;
  bool ready = false;
  String? syncError;
  Member? me;
  List<Member> members = [];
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
        await Supabase.initialize(url: _url, publishableKey: _publishableKey);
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

  Future<void> signIn(String name, String password) async {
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
            body: {'name': name.trim(), 'password': password},
          )
          .timeout(const Duration(seconds: 20));
      await client.auth.recoverSession(jsonEncode(response.data));
      await _openSession();
      if (me == null) {
        throw ApiFailure(syncError ?? 'Could not open your family space.');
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
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'family_photos',
          callback: (_) => unawaited(loadPhotos()),
        )
        .subscribe();
    _timer = Timer.periodic(const Duration(seconds: 18), (_) {
      unawaited(_loadRoster());
      unawaited(loadPhotos());
      if (_chatOpened) unawaited(refresh());
    });
  }

  void openChat() {
    _chatOpened = true;
    unawaited(refresh());
  }

  void enterDemo() {
    demo = true;
    me = _demoMembers.first;
    members = _demoMembers;
    final now = DateTime.now();
    messages = [
      Message(
        1,
        2,
        'Sibusiso',
        'Who’s coming over on Sunday? 🍲',
        now.subtract(const Duration(hours: 3)),
      ),
      Message(
        2,
        3,
        'Amahle',
        'I’m in! I’ll bring something sweet 💜',
        now.subtract(const Duration(hours: 2)),
      ),
      Message(
        3,
        4,
        'Lwazi',
        'Can we make it a game night too? 🎲',
        now.subtract(const Duration(minutes: 36)),
      ),
    ];
    syncError = null;
    _notify();
  }

  Future<void> _loadRoster() async {
    final client = _client;
    final userId = client?.auth.currentUser?.id;
    if (_disposed || userId == null || demo || _rosterLoading) return;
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
      me = roster.where((member) => member.userId == userId).firstOrNull;
      if (me == null) {
        _clear();
        await client.auth.signOut(scope: SignOutScope.local);
        syncError = 'This account does not have access to the family space.';
        return;
      }
      members = roster;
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
    if (_disposed || userId == null || demo) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    final sendVersion = _sendVersion;
    if (!_chatLoaded) {
      chatLoading = true;
      _notify();
    }
    try {
      final rows = await client!
          .from('family_messages')
          .select(_messageFields)
          .order('id', ascending: false)
          .limit(100)
          .timeout(const Duration(seconds: 10));
      if (client.auth.currentUser?.id != userId) return;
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
      chatLoading = false;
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
    if (_disposed || demo || userId == null || galleryLoading) return;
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
          members = [
            for (final entry in members)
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
    try {
      final message = demo
          ? Message(
              messages.isEmpty ? 1 : messages.last.id + 1,
              author.id,
              author.name,
              body,
              DateTime.now(),
            )
          : Message.fromJson(
              await _client!
                  .from('family_messages')
                  .insert({'member_id': author.id, 'body': body})
                  .select(_messageFields)
                  .single()
                  .timeout(const Duration(seconds: 12)),
            );
      if (me?.id != author.id) return;
      _sendVersion++;
      _mergeMessages([message]);
      _notify();
    } catch (_) {
      throw const ApiFailure(
        'Could not confirm the message was sent. Check the conversation before retrying.',
      );
    }
  }

  Future<String> issueInvite(String name) async {
    try {
      return await _client!
          .rpc<String>(
            'family_issue_named_invite',
            params: {'invite_name': name},
          )
          .timeout(const Duration(seconds: 12));
    } on PostgrestException catch (error) {
      throw ApiFailure(error.message);
    } catch (_) {
      throw const ApiFailure('Could not create the invitation. Try again.');
    }
  }

  Future<void> signOut() async {
    try {
      if (!demo) await _client?.auth.signOut(scope: SignOutScope.local);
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
    messages = [];
    members = [];
    photos = [];
    morePhotos = false;
    _chatOpened = false;
    _chatLoaded = false;
    galleryError = null;
    _imageLinks.clear();
    syncError = null;
    demo = false;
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
