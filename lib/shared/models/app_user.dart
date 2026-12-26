/// Core authenticated user model shared across auth and profile features.
final class AppUser {
  const AppUser({
    required this.uid,
    required this.displayName,
    required this.email,
    this.phoneNumber,
    this.providerIds = const [],
    this.about,
    this.isOnline = false,
    this.lastSeen,
  });

  final String uid;
  final String displayName;
  final String email;
  final String? phoneNumber;
  final List<String> providerIds;
  final String? about;
  final bool isOnline;
  final DateTime? lastSeen;

  bool get hasPhoneProvider =>
      providerIds.contains('phone') ||
      (phoneNumber != null && phoneNumber!.trim().isNotEmpty);

  bool get hasEmailProvider =>
      providerIds.contains('password') || email.trim().isNotEmpty;

  AppUser copyWith({
    String? uid,
    String? displayName,
    String? email,
    String? phoneNumber,
    List<String>? providerIds,
    String? about,
    bool? isOnline,
    DateTime? lastSeen,
  }) {
    return AppUser(
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      providerIds: providerIds ?? this.providerIds,
      about: about ?? this.about,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }
}
