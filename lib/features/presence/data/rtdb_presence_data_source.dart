import 'dart:async';

import 'package:firebase_database/firebase_database.dart';

import '../domain/presence_model.dart';

/// Firebase Realtime Database data source for `presence/` and `typing/`.
class RtdbPresenceDataSource {
  RtdbPresenceDataSource({required this._database});

  final FirebaseDatabase _database;

  StreamSubscription<DatabaseEvent>? _connectedSub;
  DatabaseReference? _activeConnectionRef;
  String? _activeUid;

  DatabaseReference _connectionsRef(String uid) =>
      _database.ref('presence/$uid/connections');

  DatabaseReference _lastSeenRef(String uid) =>
      _database.ref('presence/$uid/lastSeen');

  DatabaseReference _typingRef(String chatId, String uid) =>
      _database.ref('typing/$chatId/$uid');

  Future<void> startPresence(String uid) async {
    if (_activeUid == uid && _connectedSub != null) return;
    await stopPresence(_activeUid ?? uid);

    _activeUid = uid;
    final connectedRef = _database.ref('.info/connected');

    _connectedSub = connectedRef.onValue.listen((event) async {
      final isConnected = event.snapshot.value == true;
      if (!isConnected || _activeUid != uid) return;

      // Reuse or create a unique connection node for this device session.
      _activeConnectionRef ??= _connectionsRef(uid).push();
      final connRef = _activeConnectionRef!;
      final lastSeenRef = _lastSeenRef(uid);

      await connRef.onDisconnect().remove();
      await lastSeenRef.onDisconnect().set(ServerValue.timestamp);
      await connRef.set(true);
    });
  }

  Future<void> stopPresence(String uid) async {
    await _connectedSub?.cancel();
    _connectedSub = null;

    final connRef = _activeConnectionRef;
    _activeConnectionRef = null;
    _activeUid = null;

    if (connRef != null) {
      try {
        await connRef.remove();
        await _lastSeenRef(uid).set(ServerValue.timestamp);
      } catch (_) {
        // Best-effort cleanup if offline; onDisconnect handles server-side cleanup.
      }
    }
  }

  Stream<UserPresence> watchUserPresence(String uid) {
    return _database.ref('presence/$uid').onValue.map((event) {
      final raw = event.snapshot.value;
      if (raw is! Map) {
        return const UserPresence();
      }

      final connections = raw['connections'];
      final isOnline = connections is Map && connections.isNotEmpty;

      DateTime? lastSeen;
      final rawLastSeen = raw['lastSeen'];
      if (rawLastSeen is int) {
        lastSeen = DateTime.fromMillisecondsSinceEpoch(rawLastSeen);
      }

      return UserPresence(isOnline: isOnline, lastSeen: lastSeen);
    });
  }

  Future<void> setTyping({
    required String chatId,
    required String uid,
    required bool isTyping,
  }) async {
    final ref = _typingRef(chatId, uid);
    if (isTyping) {
      await ref.onDisconnect().remove();
      await ref.set(true);
    } else {
      await ref.remove();
    }
  }

  Stream<bool> watchPeerTyping({
    required String chatId,
    required String peerUid,
  }) {
    return _typingRef(chatId, peerUid)
        .onValue
        .map((event) => event.snapshot.value == true);
  }
}
