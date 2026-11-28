import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

class Member {
  const Member(this.id, this.name);
  Member.fromJson(Json json) : this(json['id'] as int, json['name'] as String);

  final int id;
  final String name;
}

class Message {
  const Message(this.id, this.memberId, this.author, this.body, this.sentAt);
  Message.fromJson(Json json)
    : this(
        json['id'] as int,
        json['member_id'] as int,
        json['author'] as String,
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
  const ApiFailure(this.message, [this.status]);
  final String message;
  final int? status;

  @override
  String toString() => message;
}

class Family extends ChangeNotifier {
  static const _configuredUrl = String.fromEnvironment('MANZINI_API_URL');
  static const _sessionKey = 'manzini.session';
  static final _storage = SharedPreferencesAsync();
  static const _demoMembers = [
    Member(1, 'Nandi'),
    Member(2, 'Sibusiso'),
    Member(3, 'Amahle'),
    Member(4, 'Lwazi'),
  ];

  final _client = http.Client();
  final String baseUrl = _configuredUrl == 'same-origin' && kIsWeb
      ? Uri.base.origin
      : _configuredUrl.replaceFirst(RegExp(r'/+$'), '');
  String? _token;
  Timer? _timer;
  bool demo = false;
  bool ready = false;
  String? syncError;
  Member? me;
  List<Member> members = [];
  List<Message> messages = [];
  bool _refreshing = false;

  bool get configured => baseUrl.isNotEmpty && baseUrl != 'same-origin';

  Future<void> initialize() async {
    try {
      if (configured) {
        _token = await _storage.getString(_sessionKey);
        if (_token != null) {
          await refresh();
          if (_token != null) _startPolling();
        }
      }
    } finally {
      ready = true;
      notifyListeners();
    }
  }

  Future<Json> _request(String path, {Json? data}) async {
    final url = Uri.parse('$baseUrl/api/$path');
    final headers = {
      if (_token case final token?) 'Authorization': 'Bearer $token',
      if (data != null) 'Content-Type': 'application/json',
    };
    try {
      final response =
          await (data == null
                  ? _client.get(url, headers: headers)
                  : _client.post(url, headers: headers, body: jsonEncode(data)))
              .timeout(const Duration(seconds: 12));
      final json = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
      if (response.statusCode != 200) {
        throw ApiFailure(json['error'] as String, response.statusCode);
      }
      return json;
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure('Could not reach the family space. Try again.');
    }
  }

  Future<void> signIn(String email, String password, {String? code}) async {
    final result = await _request(
      code == null ? 'login' : 'join',
      data: {
        'email': email.trim(),
        'password': password,
        if (code != null) 'code': code.trim(),
      },
    );
    _token = result['token'] as String;
    try {
      await _storage.setString(_sessionKey, _token!);
      await refresh();
      if (me == null) {
        throw ApiFailure(syncError ?? 'Could not open your family space.');
      }
      _startPolling();
    } catch (_) {
      await _clear();
      rethrow;
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => unawaited(refresh()),
    );
  }

  void enterDemo() {
    _timer?.cancel();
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
    notifyListeners();
  }

  Future<void> refresh() async {
    final token = _token;
    if (_refreshing || token == null || demo) return;
    _refreshing = true;
    try {
      final data = await _request('family');
      if (_token != token || demo) return;
      me = Member.fromJson(data['me'] as Json);
      members = (data['members'] as List)
          .cast<Json>()
          .map(Member.fromJson)
          .toList();
      final incoming = (data['messages'] as List)
          .cast<Json>()
          .map(Message.fromJson)
          .toList();
      // A send response may have arrived while this snapshot was in flight.
      if (messages.isEmpty ||
          (incoming.isNotEmpty && incoming.last.id >= messages.last.id)) {
        messages = incoming;
      }
      syncError = null;
    } on ApiFailure catch (error) {
      if (_token != token || demo) return;
      if (error.status == 401) {
        await _clear();
      }
      syncError = error.message;
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  Future<void> send(String body) async {
    final author = me!;
    final token = _token;
    final message = demo
        ? Message(
            messages.isEmpty ? 1 : messages.last.id + 1,
            author.id,
            author.name,
            body,
            DateTime.now(),
          )
        : Message.fromJson(await _request('messages', data: {'body': body}));
    if (_token != token || me == null) return;
    if (!messages.any((entry) => entry.id == message.id)) {
      messages = [...messages, message]..sort((a, b) => a.id.compareTo(b.id));
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    if (_token != null && !demo) await _request('logout', data: {});
    await _clear();
    notifyListeners();
  }

  Future<void> _clear() async {
    final hadSession = _token != null;
    _timer?.cancel();
    _token = null;
    me = null;
    messages = [];
    members = [];
    syncError = null;
    demo = false;
    if (hadSession) await _storage.remove(_sessionKey);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }
}
