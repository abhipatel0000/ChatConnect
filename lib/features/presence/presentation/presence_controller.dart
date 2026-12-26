import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_service.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../settings/presentation/privacy_settings_provider.dart';
import '../data/rtdb_presence_providers.dart';
import '../domain/presence_model.dart';
import '../domain/presence_repository.dart';

export '../data/rtdb_presence_providers.dart';

/// Automatically manages the signed-in user's RTDB presence lifecycle.
final presenceSessionProvider = Provider<void>((ref) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  final authState = ref.watch(authControllerProvider);
  final showOnlineStatus = ref.watch(
    privacySettingsProvider.select((s) => s.showOnlineStatus),
  );
  final repo = ref.watch(presenceRepositoryProvider);

  if (!initStatus.isInitialized) return;

  final uid = authState.user?.uid;
  if (authState.isAuthenticated && uid != null) {
    if (!showOnlineStatus) {
      repo.stopPresence(uid);
      return;
    }

    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    if (lifecycleState == null ||
        lifecycleState == AppLifecycleState.resumed) {
      repo.startPresence(uid);
    }

    final listener = AppLifecycleListener(
      onResume: () => repo.startPresence(uid),
      onPause: () => repo.stopPresence(uid),
      onHide: () => repo.stopPresence(uid),
      onDetach: () => repo.stopPresence(uid),
    );

    ref.onDispose(() {
      listener.dispose();
      repo.stopPresence(uid);
    });
  }
});

/// Streams real-time online status and last seen for [uid], respecting local
/// privacy preferences.
final userPresenceProvider = StreamProvider.family<UserPresence, String>((
  ref,
  uid,
) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized || uid.isEmpty) {
    return Stream<UserPresence>.value(const UserPresence());
  }
  final privacy = ref.watch(privacySettingsProvider);
  if (!privacy.showOnlineStatus && !privacy.showLastSeen) {
    return Stream<UserPresence>.value(const UserPresence());
  }
  return ref.watch(presenceRepositoryProvider).watchUserPresence(uid).map(
    (presence) => UserPresence(
      isOnline: privacy.showOnlineStatus ? presence.isOnline : false,
      lastSeen: privacy.showLastSeen ? presence.lastSeen : null,
    ),
  );
});

/// Streams whether [peerUid] is currently typing in [chatId].
final peerTypingProvider =
    StreamProvider.family<bool, ({String chatId, String peerUid})>((
  ref,
  args,
) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  if (!initStatus.isInitialized ||
      args.chatId.isEmpty ||
      args.peerUid.isEmpty) {
    return Stream<bool>.value(false);
  }
  return ref.watch(presenceRepositoryProvider).watchPeerTyping(
        chatId: args.chatId,
        peerUid: args.peerUid,
      );
});

/// Debounces keystrokes so RTDB typing state is not written on every keystroke.
class TypingDebouncer {
  TypingDebouncer({
    required this._repository,
    required this.chatId,
    required this.uid,
    this.inactivityDuration = const Duration(milliseconds: 2500),
  });

  final PresenceRepository _repository;
  final String chatId;
  final String uid;
  final Duration inactivityDuration;

  Timer? _inactivityTimer;
  bool _isCurrentlyTyping = false;

  void onTextChanged(String text) {
    if (uid.isEmpty || chatId.isEmpty) return;

    if (text.trim().isEmpty) {
      stopTyping();
      return;
    }

    if (!_isCurrentlyTyping) {
      _isCurrentlyTyping = true;
      _repository.setTyping(
        chatId: chatId,
        uid: uid,
        isTyping: true,
      );
    }

    _inactivityTimer?.cancel();
    _inactivityTimer = Timer(inactivityDuration, stopTyping);
  }

  void stopTyping() {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;

    if (_isCurrentlyTyping) {
      _isCurrentlyTyping = false;
      _repository.setTyping(
        chatId: chatId,
        uid: uid,
        isTyping: false,
      );
    }
  }

  void dispose() {
    stopTyping();
  }
}
