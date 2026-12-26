-- =============================================================================
-- ChatConnect Phase 11: Private Supabase Storage Bucket (Zero-Trust Setup)
-- =============================================================================
-- Safe to run in Supabase Dashboard -> SQL Editor.
-- Does NOT alter Supabase-managed `storage.objects` or change ownership.
--
-- Security model:
--   1. Bucket `chat-attachments` is PRIVATE (public = false).
--   2. No INSERT, SELECT, UPDATE, or DELETE policies are granted to `anon` or
--      `authenticated` for this bucket. Because `storage.objects` already has
--      RLS enabled by Supabase Storage, direct client access is DENIED by
--      default.
--   3. All upload, download, and delete authorizations MUST go through the
--      trusted `storage-authorize` Supabase Edge Function, which:
--        - Cryptographically verifies the caller's Firebase ID token (JWKS).
--        - Queries Firestore REST API to verify real `chats/{chatId}` existence,
--          `participants` membership, `blockedUsers`, and message deletion state.
--        - Enforces sender-only uploads/deletes, immutable paths (upsert=false),
--          MIME allowlists, and file-size limits.
--        - Issues short-lived signed URLs via server-side `service_role`.
--   4. Neither `service_role` nor Firebase Admin keys are ever sent to Flutter.
-- =============================================================================

-- 1. Create or update the private bucket (idempotent)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'chat-attachments',
  'chat-attachments',
  false,
  10485760, -- 10 MB hard ceiling (documents 10 MB, images/voice 5 MB)
  array[
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'text/plain',
    'text/csv',
    'audio/mp4',
    'audio/m4a',
    'audio/aac',
    'audio/x-m4a'
  ]
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- 2. Remove the old chatId-parsing policies (replaced by server-side Firestore verification)
drop policy if exists "chat_attachments_select_participant" on storage.objects;
drop policy if exists "chat_attachments_insert_owner" on storage.objects;
drop policy if exists "chat_attachments_delete_owner" on storage.objects;

-- 3. Remove the old path-only helper functions if previously created
drop function if exists app_security.is_chat_object_owner(text);
drop function if exists app_security.is_chat_participant(text);
drop function if exists app_security.is_valid_chat_object_path(text);
drop function if exists app_security.firebase_uid();

-- =============================================================================
-- 4. Public bucket for user profile photos (`profile-photos`)
-- =============================================================================
-- Security model:
--   - Bucket `profile-photos` is PUBLIC for read-only delivery (avatars are
--     already exposed via `publicProfiles/{uid}` and cached by Flutter).
--   - No INSERT, UPDATE, or DELETE policies are granted to `anon` or
--     `authenticated` on `storage.objects`.
--   - All uploads and deletions MUST go through the `storage-authorize` Edge
--     Function (`avatar_upload` / `avatar_delete`), which verifies the caller's
--     Firebase ID token and builds canonical `avatars/{uid}/{photoId}.{ext}`
--     paths server-side using `service_role`.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profile-photos',
  'profile-photos',
  true,
  2097152, -- 2 MB hard ceiling for compressed profile photos
  array[
    'image/jpeg',
    'image/png',
    'image/webp'
  ]
)
on conflict (id) do update set
  public = true,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;
