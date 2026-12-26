import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/route_constants.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/firebase_service.dart';
import '../../../shared/models/chat_models.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../chats/presentation/chat_list_controller.dart';
import '../data/push_notification_service.dart';
import 'notification_settings_provider.dart';

/// Automatically initializes FCM, syncs the user's device token, handles
/// notification taps, and removes the token on sign-out or opt-out.
final pushNotificationSessionProvider = Provider<void>((ref) {
  final initStatus = ref.watch(firebaseInitStatusProvider);
  final authState = ref.watch(authControllerProvider);
  final enabled = ref.watch(notificationsEnabledProvider);
  final service = ref.watch(pushNotificationServiceProvider);

  if (!initStatus.isInitialized) return;

  service.initialize(
    getActiveChatId: () => ref.read(activeChatIdProvider),
    onNotificationTap: (data) {
      final chatId = data['chatId']?.toString() ?? '';
      if (chatId.isEmpty) return;

      final isGroup = data['isGroup'] == 'true' || chatId.startsWith('grp_');
      final senderId = data['senderId']?.toString() ?? '';
      final peerName = data['peerName']?.toString() ?? 'ChatConnect User';

      final preview = ChatPreview(
        id: chatId,
        peerId: isGroup ? '' : senderId,
        peerName: peerName,
        peerUsername: isGroup ? 'group' : 'user',
        avatarColorValue: 0xFF0F766E,
        lastMessage: '',
        timestampLabel: '',
        lastSeenLabel: '',
        isGroup: isGroup,
      );

      ref.read(goRouterProvider).pushNamed(
            RouteConstants.chatDetailName,
            pathParameters: {'chatId': chatId},
            extra: preview,
          );
    },
  );

  final uid = authState.user?.uid;
  if (authState.isAuthenticated && uid != null && uid.isNotEmpty) {
    if (enabled) {
      service.registerForUser(uid);
    } else {
      service.unregisterForUser(uid);
    }

    ref.onDispose(() {
      service.unregisterForUser(uid);
    });
  }
});
