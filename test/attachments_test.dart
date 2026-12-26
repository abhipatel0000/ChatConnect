import 'package:chat_connect/core/config/supabase_config.dart';
import 'package:chat_connect/features/attachments/domain/attachment_models.dart';
import 'package:chat_connect/features/chats/domain/message_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AttachmentUtils.buildStoragePath & sanitizeFileName', () {
    test('builds deterministic RLS-compliant storage path', () {
      final path = AttachmentUtils.buildStoragePath(
        chatId: 'alice_bob',
        senderId: 'alice',
        messageId: 'msg123',
        fileName: 'My Report (Final).pdf',
      );
      expect(path, 'chats/alice_bob/alice/msg123/My_Report_Final_.pdf');
    });

    test('strips traversal and directory separators from filename', () {
      final safe = AttachmentUtils.sanitizeFileName('../../secret/../file.txt');
      expect(safe.contains('..'), isFalse);
      expect(safe.contains('/'), isFalse);
      expect(safe, 'file.txt');
    });

    test('falls back when filename is empty or dots', () {
      expect(AttachmentUtils.sanitizeFileName('..'), 'attachment');
      expect(AttachmentUtils.sanitizeFileName('   '), 'attachment');
    });
  });

  group('AttachmentUtils.validateAttachment', () {
    test('accepts valid image within 5 MB limit', () {
      final res = AttachmentUtils.validateAttachment(
        type: MessageContentType.image,
        fileName: 'photo.jpg',
        fileSize: 2 * 1024 * 1024,
      );
      expect(res.isValid, isTrue);
      expect(res.mimeType, 'image/jpeg');
    });

    test('rejects image exceeding 5 MB limit', () {
      final res = AttachmentUtils.validateAttachment(
        type: MessageContentType.image,
        fileName: 'huge.png',
        fileSize: SupabaseConfig.maxImageBytes + 1,
      );
      expect(res.isValid, isFalse);
    });

    test('accepts all allowed document formats up to 10 MB', () {
      for (final ext in ['pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'csv']) {
        final res = AttachmentUtils.validateAttachment(
          type: MessageContentType.file,
          fileName: 'doc.$ext',
          fileSize: 1024,
        );
        expect(res.isValid, isTrue, reason: 'Expected .$ext to be allowed');
      }
    });

    test('rejects disallowed executable document types', () {
      for (final bad in ['app.apk', 'script.sh', 'run.exe', 'macro.js']) {
        final res = AttachmentUtils.validateAttachment(
          type: MessageContentType.file,
          fileName: bad,
          fileSize: 512,
        );
        expect(res.isValid, isFalse, reason: 'Expected $bad to be rejected');
      }
    });

    test('rejects document exceeding 10 MB limit', () {
      final res = AttachmentUtils.validateAttachment(
        type: MessageContentType.file,
        fileName: 'report.pdf',
        fileSize: SupabaseConfig.maxDocumentBytes + 1,
      );
      expect(res.isValid, isFalse);
    });

    test('accepts voice note m4a within 5 MB and rejects oversized', () {
      final ok = AttachmentUtils.validateAttachment(
        type: MessageContentType.voice,
        fileName: 'voice_1.m4a',
        fileSize: 512 * 1024,
      );
      expect(ok.isValid, isTrue);
      expect(ok.mimeType, 'audio/mp4');

      final tooBig = AttachmentUtils.validateAttachment(
        type: MessageContentType.voice,
        fileName: 'voice_2.m4a',
        fileSize: SupabaseConfig.maxVoiceBytes + 1,
      );
      expect(tooBig.isValid, isFalse);
    });

    test('rejects empty 0-byte files', () {
      final res = AttachmentUtils.validateAttachment(
        type: MessageContentType.file,
        fileName: 'empty.txt',
        fileSize: 0,
      );
      expect(res.isValid, isFalse);
    });
  });

  group('Formatting helpers', () {
    test('formatFileSize formats B, KB, MB', () {
      expect(AttachmentUtils.formatFileSize(500), '500 B');
      expect(AttachmentUtils.formatFileSize(1536), '1.5 KB');
      expect(AttachmentUtils.formatFileSize(2 * 1024 * 1024), '2.0 MB');
    });

    test('formatDurationMs formats m:ss', () {
      expect(AttachmentUtils.formatDurationMs(0), '0:00');
      expect(AttachmentUtils.formatDurationMs(7000), '0:07');
      expect(AttachmentUtils.formatDurationMs(102000), '1:42');
    });

    test('previewTextFor returns expected chat list previews', () {
      expect(
        AttachmentUtils.previewTextFor(
          type: MessageContentType.image,
          fileName: 'pic.jpg',
        ),
        '📷 Photo',
      );
      expect(
        AttachmentUtils.previewTextFor(
          type: MessageContentType.image,
          fileName: 'pic.jpg',
          caption: 'Sunset',
        ),
        '📷 Sunset',
      );
      expect(
        AttachmentUtils.previewTextFor(
          type: MessageContentType.file,
          fileName: 'invoice.pdf',
        ),
        '📎 invoice.pdf',
      );
      expect(
        AttachmentUtils.previewTextFor(
          type: MessageContentType.voice,
          fileName: 'voice.m4a',
        ),
        '🎤 Voice message',
      );
    });
  });

  group('MessageModel backward compatibility & attachment parsing', () {
    test('parses legacy text message without attachment fields', () {
      final msg = MessageModel.fromMap('m1', {
        'messageId': 'm1',
        'senderId': 'u1',
        'text': 'Hello',
        'messageType': 'text',
        'status': 'read',
      });
      expect(msg.contentType, MessageContentType.text);
      expect(msg.isAttachment, isFalse);
      expect(msg.storagePath, isNull);
      expect(msg.fileSize, isNull);
      expect(msg.status, MessageReceiptStatus.read);
    });

    test('parses image/file/voice messages with attachment metadata', () {
      final msg = MessageModel.fromMap('m2', {
        'messageId': 'm2',
        'senderId': 'u1',
        'text': '',
        'messageType': 'voice',
        'status': 'delivered',
        'storagePath': 'chats/u1_u2/u1/m2/voice.m4a',
        'fileName': 'voice.m4a',
        'mimeType': 'audio/mp4',
        'fileSize': 42000,
        'durationMs': 8400,
        'uploadStatus': 'uploaded',
      });
      expect(msg.contentType, MessageContentType.voice);
      expect(msg.isAttachment, isTrue);
      expect(msg.storagePath, 'chats/u1_u2/u1/m2/voice.m4a');
      expect(msg.fileSize, 42000);
      expect(msg.durationMs, 8400);
      expect(msg.isAttachmentDeleted, isFalse);
    });
  });
}
