import '../../profile/domain/username_helper.dart';

/// Publicly discoverable profile fields (never includes private email).
final class DiscoveredUser {
  const DiscoveredUser({
    required this.uid,
    required this.name,
    required this.username,
    required this.avatarInitials,
    this.avatarColorValue = 0xFF0F766E,
    this.avatarUrl,
    this.about = 'Available on ChatConnect',
  });

  final String uid;
  final String name;
  final String username;
  final String avatarInitials;
  final int avatarColorValue;
  final String? avatarUrl;
  final String about;

  factory DiscoveredUser.fromMap(Map<String, dynamic> map) {
    final name = (map['name'] as String?) ?? 'ChatConnect User';
    final rawAvatarUrl = (map['avatarUrl'] as String?)?.trim();
    return DiscoveredUser(
      uid: (map['uid'] as String?) ?? '',
      name: name,
      username: (map['username'] as String?) ?? '',
      avatarInitials: (map['avatarInitials'] as String?) ??
          UsernameHelper.computeInitials(name),
      avatarColorValue: (map['avatarColorValue'] as int?) ?? 0xFF0F766E,
      avatarUrl:
          (rawAvatarUrl != null && rawAvatarUrl.isNotEmpty) ? rawAvatarUrl : null,
      about: (map['about'] as String?) ?? 'Available on ChatConnect',
    );
  }
}
