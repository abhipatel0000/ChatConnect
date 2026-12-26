/// Centralized configuration for Supabase Storage and attachment limits.
///
/// Values for [supabaseUrl] and [supabaseAnonKey] are injected at build/run time:
/// ```bash
/// flutter run \
///   --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=<publishable-or-anon-key>
/// ```
/// Never place a Supabase `service_role` key or Firebase Admin key here.
abstract final class SupabaseConfig {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Private Supabase Storage bucket created by `supabase/storage_setup.sql`.
  static const String attachmentsBucket = 'chat-attachments';

  /// Public-read Supabase Storage bucket for user profile photos.
  /// Writes and deletes are authorized server-side via `storage-authorize`.
  static const String profilePhotosBucket = 'profile-photos';

  /// Edge Function that provisions the Firebase custom claim `role: 'authenticated'`.
  static const String roleProvisionFunction = 'provision-firebase-role';

  /// Zero-trust Edge Function that verifies real Firestore chat membership,
  /// block status, ownership, and message deletion state before issuing
  /// single-use/short-lived signed Storage URLs or deleting objects.
  static const String storageAuthorizeFunction = 'storage-authorize';

  /// Zero-cost FCM HTTP v1 Edge Function that sends push notifications to
  /// chat recipients after a message is written to Firestore.
  static const String sendPushNotificationFunction = 'send-push-notification';

  /// Lifetime of signed download URLs (short-lived, private bucket only).
  static const int signedUrlTtlSeconds = 300; // 5 minutes

  /// Centralized configurable file-size limits (approved for Phase 11).
  static const int maxImageBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxDocumentBytes = 10 * 1024 * 1024; // 10 MB
  static const int maxVoiceBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxAvatarBytes = 2 * 1024 * 1024; // 2 MB

  /// Local profile photo compression target (crisp avatar, tiny payload).
  static const int maxAvatarDimensionPx = 512;
  static const int avatarJpegQuality = 82;

  /// Maximum allowed voice note duration (10 minutes).
  static const Duration maxVoiceDuration = Duration(minutes: 10);

  /// Local image optimization targets (zero-cost client-side compression).
  static const int maxImageDimensionPx = 1600;
  static const int imageJpegQuality = 80;

  /// Allowed image extensions and MIME types.
  static const Map<String, String> allowedImageTypes = <String, String>{
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };

  /// Allowed document extensions and MIME types.
  static const Map<String, String> allowedDocumentTypes = <String, String>{
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls': 'application/vnd.ms-excel',
    'xlsx':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'txt': 'text/plain',
    'csv': 'text/csv',
  };

  /// Allowed voice note extensions and MIME types.
  static const Map<String, String> allowedVoiceTypes = <String, String>{
    'm4a': 'audio/mp4',
    'mp4': 'audio/mp4',
    'aac': 'audio/aac',
  };

  static bool get isConfigured =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  static String get normalizedBaseUrl {
    final trimmed = supabaseUrl.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// Human-readable MB label for UI messages.
  static String maxSizeLabelForBytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    return mb == mb.roundToDouble()
        ? '${mb.round()} MB'
        : '${mb.toStringAsFixed(1)} MB';
  }
}
