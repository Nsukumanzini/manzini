import 'package:flutter/foundation.dart';

import 'family.dart';

class PreviewFamily extends Family {
  static const _tester = Member(1, 'Nsuku');
  static const _sample = Member(2, 'Sample member');
  static final _expires = DateTime.utc(2026, 11, 29, 18);
  final _images = <String, String>{};
  int _photoId = 0;

  @override
  bool get configured => true;

  @override
  Future<void> initialize() async {
    ready = true;
    if (!DateTime.now().isBefore(_expires)) {
      syncError = 'This test preview has expired.';
    }
    notifyListeners();
  }

  @override
  Future<void> authenticate(
    String name,
    String password, {
    required bool signUp,
  }) async {
    if (!DateTime.now().isBefore(_expires)) {
      throw const ApiFailure('This test preview has expired.');
    }
    if (signUp) {
      throw const ApiFailure('The test account is ready. Choose Log in.');
    }
    if (name.trim().toLowerCase() != 'nsuku' || password != '123456') {
      throw const ApiFailure('That name or password does not match.');
    }
    me = _tester;
    members = [_tester, _sample];
    messages = [
      Message(
        1,
        _sample.id,
        _sample.name,
        'Welcome to the sample family chat!',
        DateTime.now(),
      ),
    ];
    notifyListeners();
  }

  @override
  Future<void> send(String body) async {
    if (me == null || body.trim().isEmpty) return;
    final id = messages.last.id + 1;
    messages = [
      ...messages,
      Message(id, _tester.id, _tester.name, body, DateTime.now()),
    ];
    notifyListeners();
  }

  @override
  String? imageUrl(String? path) => _images[path];

  @override
  Future<void> uploadPhoto(Uint8List bytes, {required bool avatar}) async {
    if (me == null) return;
    if (bytes.length > 12 * 1024 * 1024) {
      throw const ApiFailure('Choose a photo smaller than 12 MB.');
    }
    final type = switch (bytes) {
      [0xff, 0xd8, ...] => 'image/jpeg',
      [0x89, 0x50, 0x4e, 0x47, ...] => 'image/png',
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] =>
        'image/webp',
      _ => throw const ApiFailure('Choose a JPEG, PNG, or WebP photo.'),
    };
    final id = ++_photoId;
    final path = 'preview-photo-$id';
    if (avatar) {
      _images.remove(me!.avatarPath);
      me = Member(_tester.id, _tester.name, avatarPath: path);
      members = [me!, _sample];
    } else {
      photos = [
        FamilyPhoto.fromJson({
          'id': id,
          'object_path': path,
          'family_members': {'name': _tester.name},
          'created_at': DateTime.now().toIso8601String(),
        }),
        ...photos,
      ];
    }
    _images[path] = Uri.dataFromBytes(bytes, mimeType: type).toString();
    notifyListeners();
  }

  @override
  Future<void> signOut() async {
    me = null;
    members = [];
    messages = [];
    photos = [];
    _images.clear();
    notifyListeners();
  }
}
