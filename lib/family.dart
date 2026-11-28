import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Json = Map<String, dynamic>;

class Member {
  const Member(this.id, this.name, {this.userId, this.canInvite = false});
  Member.fromJson(Json json)
    : this(
        json['id'] as int,
        json['name'] as String,
        userId: json['user_id'] as String,
        canInvite: json['can_invite'] as bool,
      );

  final int id;
  final String name;
  final String? userId;
  final bool canInvite;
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
          await refresh();
          _watch();
        }
      }
    } catch (_) {
      syncError = 'Could not start the family space. Reload the app to retry.';
    } finally {
      ready = true;
      _notify();
    }
  }

  Future<void> signIn(String email, String password, {String? code}) async {
    final client = _client;
    if (client == null) {
      throw const ApiFailure(
        'Reload the app to reconnect to the family space.',
      );
    }
    final address = email.trim().toLowerCase();
    try {
      if (code != null) {
        await client.functions
            .invoke(
              'family-join',
              body: {
                'email': address,
                'password': password,
                'code': code.trim(),
              },
            )
            .timeout(const Duration(seconds: 20));
      }
      await client.auth
          .signInWithPassword(email: address, password: password)
          .timeout(const Duration(seconds: 15));
      await refresh();
      _watch();
      if (me == null) {
        throw ApiFailure(syncError ?? 'Could not open your family space.');
      }
    } on FunctionException catch (error) {
      final details = error.details;
      throw ApiFailure(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Could not use this invitation. Check your details and try again.',
      );
    } on AuthRetryableFetchException {
      throw const ApiFailure('Could not reach the family space. Try again.');
    } on AuthException catch (error) {
      throw ApiFailure(error.message);
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure('Could not reach the family space. Try again.');
    }
  }

  void _watch() {
    final client = _client;
    if (_disposed || _timer != null || client?.auth.currentUser == null) return;
    var channel = client!.channel('family-chat');
    for (final table in ['family_members', 'family_messages']) {
      channel = channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: table,
        callback: (_) => unawaited(refresh()),
      );
    }
    _channel = channel.subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed) unawaited(refresh());
    });
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(refresh()),
    );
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
    try {
      final data = await Future.wait([
        client!
            .from('family_members')
            .select('id, user_id, name, can_invite')
            .order('id'),
        client
            .from('family_messages')
            .select(_messageFields)
            .order('id', ascending: false)
            .limit(100),
      ]).timeout(const Duration(seconds: 12));
      if (client.auth.currentUser?.id != userId) return;
      final roster = data.first.map(Member.fromJson).toList();
      me = roster.where((member) => member.userId == userId).firstOrNull;
      if (me == null) {
        _clear();
        await client.auth.signOut(scope: SignOutScope.local);
        syncError = 'This account does not have access to the family space.';
        return;
      }
      members = roster;
      final snapshot = data.last.reversed.map(Message.fromJson);
      if (sendVersion == _sendVersion) {
        messages = snapshot.toList();
      } else {
        _mergeMessages(snapshot);
      }
      syncError = null;
    } catch (_) {
      if (client?.auth.currentUser?.id == userId) {
        syncError = 'Could not sync with the family space. Retrying…';
      }
    } finally {
      _refreshing = false;
      _notify();
      if (_refreshAgain) {
        _refreshAgain = false;
        unawaited(refresh());
      }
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

  Future<String> issueInvite(String name, String email) async {
    try {
      return await _client!
          .rpc<String>(
            'family_issue_invite',
            params: {'invite_name': name, 'invite_email': email},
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
