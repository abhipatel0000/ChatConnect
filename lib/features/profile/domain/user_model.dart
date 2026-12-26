import 'package:cloud_firestore/cloud_firestore.dart';

import 'username_helper.dart';

/// Private + full user profile stored at `users/{uid}`.
final class UserModel {
  const UserModel({
    required this.uid,
    required this.name,
    required this.username,
    required this.normalizedUsername,
    required this.email,
    required this.avatarInitials,
    this.avatarColorValue = 0xFF0F766E,
    this.avatarUrl,
    this.about = 'Available on ChatConnect',
    this.createdAt,
    this.updatedAt,
  });

  final String uid;
  final String name;
  final String username;
  final String normalizedUsername;
  final String email;
  final String avatarInitials;
  final int avatarColorValue;
  final String? avatarUrl;
  final String about;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get hasAvatar => avatarUrl != null && avatarUrl!.trim().isNotEmpty;

  factory UserModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserModel.fromMap(doc.id, data);
  }

  factory UserModel.fromMap(String uid, Map<String, dynamic> data) {
    final name = (data['name'] as String?) ?? '';
    final username = (data['username'] as String?) ?? '';
    return UserModel(
      uid: (data['uid'] as String?) ?? uid,
      name: name,
      username: username,
      normalizedUsername: (data['normalizedUsername'] as String?) ??
          UsernameHelper.normalize(username),
      email: (data['email'] as String?) ?? '',
      avatarInitials: (data['avatarInitials'] as String?) ??
          UsernameHelper.computeInitials(name),
      avatarColorValue: (data['avatarColorValue'] as int?) ?? 0xFF0F766E,
      avatarUrl: _parseAvatarUrl(data['avatarUrl']),
      about: (data['about'] as String?) ?? 'Available on ChatConnect',
      createdAt: _parseTimestamp(data['createdAt']),
      updatedAt: _parseTimestamp(data['updatedAt']),
    );
  }

  /// Private user document (`users/{uid}`) including `email`.
  Map<String, dynamic> toPrivateCreateMap() {
    return <String, dynamic>{
      'uid': uid,
      'name': name,
      'username': username,
      'normalizedUsername': normalizedUsername,
      'email': email,
      'about': about,
      'avatarInitials': avatarInitials,
      'avatarColorValue': avatarColorValue,
      if (avatarUrl != null && avatarUrl!.isNotEmpty) 'avatarUrl': avatarUrl,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Publicly discoverable profile (`publicProfiles/{uid}`) excluding `email`.
  Map<String, dynamic> toPublicMap({bool isCreate = false}) {
    return <String, dynamic>{
      'uid': uid,
      'name': name,
      'username': username,
      'normalizedUsername': normalizedUsername,
      'about': about,
      'avatarInitials': avatarInitials,
      'avatarColorValue': avatarColorValue,
      if (avatarUrl != null && avatarUrl!.isNotEmpty) 'avatarUrl': avatarUrl,
      if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  UserModel copyWith({
    String? uid,
    String? name,
    String? username,
    String? normalizedUsername,
    String? email,
    String? avatarInitials,
    int? avatarColorValue,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? about,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      username: username ?? this.username,
      normalizedUsername: normalizedUsername ?? this.normalizedUsername,
      email: email ?? this.email,
      avatarInitials: avatarInitials ?? this.avatarInitials,
      avatarColorValue: avatarColorValue ?? this.avatarColorValue,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      about: about ?? this.about,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static String? _parseAvatarUrl(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static DateTime? _parseTimestamp(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is UserModel &&
            other.uid == uid &&
            other.name == name &&
            other.username == username &&
            other.normalizedUsername == normalizedUsername &&
            other.email == email &&
            other.avatarInitials == avatarInitials &&
            other.avatarColorValue == avatarColorValue &&
            other.avatarUrl == avatarUrl &&
            other.about == about);
  }

  @override
  int get hashCode => Object.hash(
        uid,
        name,
        username,
        normalizedUsername,
        email,
        avatarInitials,
        avatarColorValue,
        avatarUrl,
        about,
      );
}
