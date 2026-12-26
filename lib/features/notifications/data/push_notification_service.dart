import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/services/firebase_service.dart';
import '../../../core/utils/logger.dart';
import '../../../firebase_options.dart';
import '../../attachments/data/supabase_auth_bridge.dart';

/// Android notification channel shared by FCM background pushes and local
/// foreground notifications.
const AndroidNotificationChannel kChatMessagesChannel =
    AndroidNotificationChannel(
  'chat_messages',
  'Chat messages',
  description: 'Notifications for new messages in ChatConnect.',
  importance: Importance.high,
);

const String kReplyActionId = 'reply';

Future<void> _ensureNotificationChannel(
  FlutterLocalNotificationsPlugin plugin,
) async {
  await plugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(kChatMessagesChannel);
}

Future<void> _showChatNotification({
  required FlutterLocalNotificationsPlugin plugin,
  required RemoteMessage message,
}) async {
  final data = message.data;
  final chatId = data['chatId']?.toString() ?? '';
  final notification = message.notification;
  final title = data['title']?.toString().trim().isNotEmpty == true
      ? data['title'].toString()
      : (notification?.title ?? data['peerName']?.toString() ?? 'ChatConnect');
  final body = data['body']?.toString().trim().isNotEmpty == true
      ? data['body'].toString()
      : (notification?.body ?? 'New message');

  final notificationId = chatId.isNotEmpty
      ? chatId.hashCode & 0x7fffffff
      : message.hashCode & 0x7fffffff;

  await plugin.show(
    id: notificationId,
    title: title,
    body: body,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        kChatMessagesChannel.id,
        kChatMessagesChannel.name,
        channelDescription: kChatMessagesChannel.description,
        importance: Importance.high,
        priority: Priority.high,
        icon: 'ic_notification',
        color: const Color(0xFF0B8468),
        tag: chatId.isEmpty ? null : chatId,
        actions: chatId.isEmpty
            ? null
            : const <AndroidNotificationAction>[
                AndroidNotificationAction(
                  kReplyActionId,
                  'Reply',
                  titleColor: Color(0xFF0B8468),
                  showsUserInterface: false,
                  allowGeneratedReplies: true,
                  cancelNotification: true,
                  semanticAction: SemanticAction.reply,
                  inputs: <AndroidNotificationActionInput>[
                    AndroidNotificationActionInput(
                      label: 'Type a message...',
                    ),
                  ],
                ),
              ],
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    ),
    payload: jsonEncode(data),
  );
}

Future<void> _sendReplyFromNotification(NotificationResponse response) async {
  final replyText = response.input?.trim() ?? '';
  final payload = response.payload;
  final notificationId = response.id;
  AppLogger.info(
    'Notification reply triggered: action=${response.actionId}, hasInput=${replyText.isNotEmpty}, hasPayload=${payload != null && payload.isNotEmpty}',
  );
  if (replyText.isEmpty || payload == null || payload.isEmpty) return;

  // Cancel the notification promptly so Android clears the inline-reply spinner.
  if (notificationId != null) {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.cancel(id: notificationId);
    } catch (e) {
      AppLogger.error('Failed to cancel replied notification', error: e);
    }
  }

  try {
    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) {
      AppLogger.info('Notification reply payload is not a JSON map');
      return;
    }

    final chatId = decoded['chatId']?.toString() ?? '';
    final peerUid = decoded['senderId']?.toString() ?? '';
    final isGroup = decoded['isGroup'] == 'true' || chatId.startsWith('grp_');
    if (chatId.isEmpty || (!isGroup && peerUid.isEmpty)) {
      AppLogger.info(
        'Notification reply missing chatId/peerUid (chatId=$chatId, peerUid=$peerUid)',
      );
      return;
    }

    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }

    // In a cold background isolate, currentUser can briefly be null until
    // Firebase Auth finishes restoring the persisted session from storage.
    var currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      try {
        currentUser = await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((u) => u != null)
            .timeout(const Duration(seconds: 4));
      } catch (_) {
        currentUser = FirebaseAuth.instance.currentUser;
      }
    }
    if (currentUser == null) {
      AppLogger.error(
        'Notification reply aborted: FirebaseAuth currentUser is null in background isolate',
      );
      return;
    }

    final senderId = currentUser.uid;
    if (!isGroup && peerUid == senderId) {
      AppLogger.info('Notification reply aborted: peerUid equals senderId');
      return;
    }

    final safeText =
        replyText.length > 4000 ? replyText.substring(0, 4000) : replyText;

    final firestore = FirebaseFirestore.instance;
    final messageId =
        '${DateTime.now().microsecondsSinceEpoch}_${senderId}_notif';
    final chatRef = firestore.collection('chats').doc(chatId);
    final msgRef = chatRef.collection('messages').doc(messageId);

    final batch = firestore.batch();
    batch.set(msgRef, <String, Object?>{
      'messageId': messageId,
      'senderId': senderId,
      'text': safeText,
      'messageType': 'text',
      'status': 'sent',
      'createdAt': FieldValue.serverTimestamp(),
      'deliveredAt': null,
      'readAt': null,
    });

    if (isGroup) {
      final chatSnap = await chatRef.get();
      final participants = (chatSnap.data()?['participants'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const <String>[];
      final updates = <String, Object?>{
        'lastMessage': safeText,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': senderId,
        'updatedAt': FieldValue.serverTimestamp(),
        'lastReadAt.$senderId': FieldValue.serverTimestamp(),
      };
      for (final uid in participants) {
        if (uid != senderId) {
          updates['unreadCounts.$uid'] = FieldValue.increment(1);
        }
      }
      batch.update(chatRef, updates);
    } else {
      batch.update(chatRef, <String, Object?>{
        'lastMessage': safeText,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': senderId,
        'updatedAt': FieldValue.serverTimestamp(),
        'unreadCounts.$peerUid': FieldValue.increment(1),
      });
    }

    await batch.commit();
    AppLogger.info('Sent inline notification reply $messageId to chat $chatId');

    // Await push relay AFTER canceling the notification so the background
    // isolate stays alive long enough to deliver the push back to the sender.
    if (SupabaseConfig.isConfigured) {
      await _triggerPushAfterReply(
        user: currentUser,
        chatId: chatId,
        messageId: messageId,
        previewText: safeText,
      );
    }
  } catch (e, st) {
    AppLogger.error(
      'Failed to send inline notification reply',
      error: e,
      stackTrace: st,
    );
  }
}

Future<void> _triggerPushAfterReply({
  required User user,
  required String chatId,
  required String messageId,
  required String previewText,
}) async {
  try {
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) return;

    final endpoint =
        '${SupabaseConfig.normalizedBaseUrl}/functions/v1/${SupabaseConfig.sendPushNotificationFunction}';
    await Dio().post<Map<String, dynamic>>(
      endpoint,
      data: <String, String>{
        'chatId': chatId,
        'messageId': messageId,
        'previewText': previewText,
        'messageType': 'text',
      },
      options: Options(
        headers: <String, String>{
          'Authorization': 'Bearer $idToken',
          'apikey': SupabaseConfig.supabaseAnonKey,
          'Content-Type': 'application/json',
        },
        sendTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
      ),
    );
  } catch (e) {
    AppLogger.error('Inline reply push trigger skipped', error: e);
  }
}

/// Top-level callback invoked when the user taps a notification action (such as
/// inline Reply) while the app is in the background or terminated.
@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse response) async {
  if (response.actionId == kReplyActionId) {
    await _sendReplyFromNotification(response);
  }
}

/// Top-level handler invoked by FCM when a message arrives while the app is
/// in the background or terminated. Marks 1-on-1 messages as `delivered`
/// (double tick) and shows a local notification with an inline Reply action.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }

    final data = message.data;
    final chatId = data['chatId']?.toString() ?? '';
    final messageId = data['messageId']?.toString() ?? '';
    final senderId = data['senderId']?.toString() ?? '';
    final isGroup = data['isGroup'] == 'true' || chatId.startsWith('grp_');

    // For data-only Android pushes, display our custom notification with Reply action.
    if (message.notification == null && data.isNotEmpty) {
      final plugin = FlutterLocalNotificationsPlugin();
      const androidSettings = AndroidInitializationSettings('ic_notification');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await plugin.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
        ),
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );
      await _ensureNotificationChannel(plugin);
      await _showChatNotification(plugin: plugin, message: message);
    }

    if (isGroup || chatId.isEmpty || messageId.isEmpty) return;

    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (currentUid.isEmpty || currentUid == senderId) return;

    final msgRef = FirebaseFirestore.instance
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId);

    final snap = await msgRef.get();
    if (!snap.exists) return;
    final status = snap.data()?['status']?.toString() ?? '';
    if (status == 'sent') {
      await msgRef.update(<String, Object?>{
        'status': 'delivered',
        'deliveredAt': FieldValue.serverTimestamp(),
        'readAt': null,
      });
    }
  } catch (e, st) {
    AppLogger.error(
      'Background FCM handler failed',
      error: e,
      stackTrace: st,
    );
  }
}

/// Manages FCM token registration, foreground local notifications, tap
/// routing, and free client-triggered push requests via Supabase Edge Function.
class PushNotificationService {
  PushNotificationService({
    required this._firestore,
    required this._authBridge,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final FirebaseFirestore _firestore;
  final SupabaseAuthBridge _authBridge;
  final Dio _dio;

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  String? _activeUid;
  String? _currentToken;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  String? Function()? _getActiveChatId;
  void Function(Map<String, dynamic> data)? _onNotificationTap;

  bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  String get _platformName {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'android',
    };
  }

  Future<void> initialize({
    required String? Function() getActiveChatId,
    required void Function(Map<String, dynamic> data) onNotificationTap,
  }) async {
    _getActiveChatId = getActiveChatId;
    _onNotificationTap = onNotificationTap;

    if (_initialized || !_isSupportedPlatform) return;
    _initialized = true;

    const androidSettings =
        AndroidInitializationSettings('ic_notification');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    await _localNotifications.initialize(
      settings: const InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.actionId == kReplyActionId) {
          unawaited(_sendReplyFromNotification(response));
          return;
        }
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            _onNotificationTap?.call(decoded);
          }
        } catch (_) {}
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    await _ensureNotificationChannel(_localNotifications);

    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
      alert: false,
      badge: true,
      sound: false,
    );

    _foregroundSub = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _onNotificationTap?.call(message.data);
    });

    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      Future.microtask(() => _onNotificationTap?.call(initialMessage.data));
    }
  }

  Future<void> registerForUser(String uid) async {
    if (!_isSupportedPlatform || uid.isEmpty) return;
    _activeUid = uid;

    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        AppLogger.info('FCM permission denied for user $uid');
        return;
      }

      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = FirebaseMessaging.instance.onRegistered.listen(
        (token) {
          if (token.isEmpty || _activeUid != uid) return;
          _currentToken = token;
          unawaited(_saveToken(uid, token));
        },
        onError: (Object error, StackTrace stackTrace) {
          AppLogger.error(
            'FCM onRegistered stream error',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );

      await FirebaseMessaging.instance.register();
    } catch (e, st) {
      AppLogger.error(
        'Failed to register FCM token',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> unregisterForUser(String uid) async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    if (_activeUid == uid) {
      _activeUid = null;
    }

    if (!_isSupportedPlatform || uid.isEmpty) return;
    final token = _currentToken;
    if (token == null || token.isEmpty) return;

    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('fcmTokens')
          .doc(_tokenDocId(token))
          .delete();
      _currentToken = null;
    } catch (e, st) {
      AppLogger.error(
        'Failed to remove FCM token',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Sends a non-blocking push notification request to the free Supabase
  /// `send-push-notification` Edge Function after a message is persisted.
  Future<void> sendPushNotification({
    required String chatId,
    required String messageId,
    required String previewText,
    required String messageType,
  }) async {
    if (!SupabaseConfig.isConfigured || chatId.isEmpty) return;

    try {
      final idToken = await _authBridge.getRawFirebaseIdToken();
      if (idToken == null || idToken.isEmpty) return;

      final endpoint =
          '${SupabaseConfig.normalizedBaseUrl}/functions/v1/${SupabaseConfig.sendPushNotificationFunction}';

      await _dio.post<Map<String, dynamic>>(
        endpoint,
        data: <String, String>{
          'chatId': chatId,
          'messageId': messageId,
          'previewText': previewText,
          'messageType': messageType,
        },
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer $idToken',
            'apikey': SupabaseConfig.supabaseAnonKey,
            'Content-Type': 'application/json',
          },
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
    } catch (e) {
      // Never block or fail message sending if the push relay is unreachable.
      AppLogger.error('send-push-notification skipped', error: e);
    }
  }

  Future<void> _saveToken(String uid, String token) async {
    final docId = _tokenDocId(token);
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('fcmTokens')
          .doc(docId)
          .set(<String, Object?>{
        'token': token,
        'platform': _platformName,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      AppLogger.info('Saved FCM token $docId for user $uid');
    } catch (e, st) {
      AppLogger.error(
        'Failed to save FCM token to Firestore',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final chatId = message.data['chatId']?.toString() ?? '';
    final activeChatId = _getActiveChatId?.call();
    // Do not show a popup notification for the chat currently open on screen.
    if (chatId.isNotEmpty && chatId == activeChatId) {
      return;
    }

    await _showChatNotification(
      plugin: _localNotifications,
      message: message,
    );
  }

  /// Generates a stable, Firestore-safe document ID for an FCM token.
  /// Uses dual 32-bit FNV-1a hashes so the arithmetic is exact on both native and JS (web).
  static String _tokenDocId(String token) {
    final bytes = utf8.encode(token);
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final b in bytes) {
      h1 = ((h1 ^ b) * 0x01000193) & 0xffffffff;
      h2 = ((h2 ^ (b + 0x9e)) * 0x01000193) & 0xffffffff;
    }
    final hex =
        '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
    return 'tok_${hex}_${bytes.length}';
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundSub?.cancel();
    _openedAppSub?.cancel();
  }
}

final pushNotificationServiceProvider =
    Provider<PushNotificationService>((ref) {
  final service = PushNotificationService(
    firestore: ref.watch(firestoreProvider),
    authBridge: ref.watch(supabaseAuthBridgeProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});
