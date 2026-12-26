import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_connect/features/attachments/domain/attachment_models.dart';
import 'package:chat_connect/features/chats/domain/message_model.dart';
import 'package:chat_connect/shared/widgets/message_bubble.dart';

void main() {
  group('MessageReply & MessageModel serialization', () {
    test('fromMessage truncates long text and preserves metadata', () {
      final longText = 'A' * 250;
      final original = MessageModel(
        messageId: 'm1',
        senderId: 'u1',
        text: longText,
      );

      final reply = MessageReply.fromMessage(
        message: original,
        senderName: 'Alice',
      );

      expect(reply.messageId, 'm1');
      expect(reply.senderId, 'u1');
      expect(reply.senderName, 'Alice');
      expect(reply.messageType, 'text');
      expect(reply.text.length, MessageReply.maxPreviewLength + 1);
      expect(reply.text.endsWith('…'), isTrue);
    });

    test('fromMessage falls back to attachment label when caption is empty', () {
      const imageMsg = MessageModel(
        messageId: 'm_img',
        senderId: 'u2',
        text: '',
        messageType: 'image',
      );
      const voiceMsg = MessageModel(
        messageId: 'm_voice',
        senderId: 'u2',
        text: '',
        messageType: 'voice',
      );

      expect(
        MessageReply.fromMessage(message: imageMsg, senderName: 'Bob')
            .previewText,
        'Photo',
      );
      expect(
        MessageReply.fromMessage(message: voiceMsg, senderName: 'Bob')
            .previewText,
        'Voice message',
      );
    });

    test('MessageModel.fromMap parses replyTo when present and null when absent',
        () {
      final withoutReply = MessageModel.fromMap('m1', {
        'messageId': 'm1',
        'senderId': 'u1',
        'text': 'Hello',
        'messageType': 'text',
        'status': 'sent',
      });
      expect(withoutReply.replyTo, isNull);

      final withReply = MessageModel.fromMap('m2', {
        'messageId': 'm2',
        'senderId': 'u2',
        'text': 'Hi back!',
        'messageType': 'text',
        'status': 'sent',
        'replyTo': {
          'messageId': 'm1',
          'senderId': 'u1',
          'senderName': 'Alice',
          'text': 'Hello',
          'messageType': 'text',
        },
      });
      expect(withReply.replyTo, isNotNull);
      expect(withReply.replyTo!.messageId, 'm1');
      expect(withReply.replyTo!.senderName, 'Alice');
      expect(withReply.replyTo!.text, 'Hello');
      expect(withReply.replyTo!.toMap()['messageId'], 'm1');
    });
  });

  group('Reply UI widgets', () {
    testWidgets('MessageBubble shows quoted reply and fires onReplyTap',
        (tester) async {
      var tapped = false;
      const msg = MessageModel(
        messageId: 'm2',
        senderId: 'u2',
        text: 'Sounds good!',
        replyTo: MessageReply(
          messageId: 'm1',
          senderId: 'u1',
          senderName: 'Alice',
          text: 'See you at 5?',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: msg,
              isOutgoing: true,
              timestampLabel: '12:00',
              replySenderLabel: 'Alice',
              onReplyTap: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('See you at 5?'), findsOneWidget);
      expect(find.text('Sounds good!'), findsOneWidget);

      await tester.tap(find.text('See you at 5?'));
      expect(tapped, isTrue);
    });

    testWidgets('MessageBubble hides quoted reply when message is deleted',
        (tester) async {
      const msg = MessageModel(
        messageId: 'm2',
        senderId: 'u2',
        text: '',
        isDeleted: true,
        replyTo: MessageReply(
          messageId: 'm1',
          senderId: 'u1',
          senderName: 'Alice',
          text: 'Secret text',
        ),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              message: msg,
              isOutgoing: true,
              timestampLabel: '12:00',
              replySenderLabel: 'Alice',
            ),
          ),
        ),
      );

      expect(find.text('Secret text'), findsNothing);
      expect(find.text('You deleted this message'), findsOneWidget);
    });

    testWidgets('SwipeToReply triggers callback on right drag past threshold',
        (tester) async {
      var replied = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SwipeToReply(
              onReply: () => replied += 1,
              child: const SizedBox(
                width: 240,
                height: 60,
                child: Text('Swipe me'),
              ),
            ),
          ),
        ),
      );

      // Left drag should not trigger reply.
      await tester.drag(find.text('Swipe me'), const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(replied, 0);

      // Short right drag below threshold should not trigger reply.
      await tester.drag(find.text('Swipe me'), const Offset(30, 0));
      await tester.pumpAndSettle();
      expect(replied, 0);

      // Right drag past threshold should trigger reply.
      await tester.drag(find.text('Swipe me'), const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(replied, 1);
    });

    testWidgets('ReplyPreviewBar displays text and handles cancel',
        (tester) async {
      var cancelled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReplyPreviewBar(
              senderLabel: 'Alice',
              previewText: 'Check this out',
              contentType: MessageContentType.text,
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      );

      expect(find.text('Replying to Alice'), findsOneWidget);
      expect(find.text('Check this out'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancel reply'));
      expect(cancelled, isTrue);
    });
  });
}
