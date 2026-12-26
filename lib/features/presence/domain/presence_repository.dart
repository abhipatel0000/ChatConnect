import 'presence_model.dart';

/// Contract for Firebase Realtime Database presence and typing indicators.
abstract interface class PresenceRepository {
  /// Begins tracking the authenticated user's connection in RTDB.
  Future<void> startPresence(String uid);

  /// Cleans up the active connection and records `lastSeen`.
  Future<void> stopPresence(String uid);

  /// Streams [UserPresence] (`isOnline` + `lastSeen`) for [uid].
  Stream<UserPresence> watchUserPresence(String uid);

  /// Updates typing state at `typing/{chatId}/{uid}` with `onDisconnect` cleanup.
  Future<void> setTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  });

  /// Streams whether [peerUid] is currently typing in [chatId].
  Stream<bool> watchPeerTyping({
    required String chatId,
    required String peerUid,
  });
}
