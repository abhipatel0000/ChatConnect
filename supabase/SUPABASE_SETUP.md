# ChatConnect Phase 11 — Supabase Setup Guide (100% Free Tier, Zero-Trust)

This project uses:
- **Firebase Auth (Spark / Free plan)** as the only identity provider.
- **Supabase Free plan** for:
  - Private Storage bucket (`chat-attachments`, **default-deny** for direct client requests).
  - Edge Function `provision-firebase-role` (assigns `role: 'authenticated'` custom claim for official Firebase Third-Party Auth).
  - Edge Function `storage-authorize` (verifies Firebase JWT + **live Firestore chat membership, `blockedUsers`, ownership, and deletion state** before issuing single-use/short-lived signed Storage URLs or deleting objects).
- **Zero billing accounts**, **zero Firebase Cloud Functions**, **zero Firebase Storage**, **zero paid add-ons**.

---

## 1. Create a Supabase Project (Free Plan)
1. Go to [https://supabase.com/dashboard](https://supabase.com/dashboard) and create a new project on the **Free** plan.
2. Copy your **Project URL** (`https://<ref>.supabase.co`) and **Publishable / Anon Key** (`Settings -> API`).
3. **Never** copy or put the `service_role` key inside Flutter.

## 2. Enable Official Firebase Third-Party Auth
1. In Supabase Dashboard, go to **Authentication -> Third-Party Auth**.
2. Click **Add Provider -> Firebase**.
3. Enter your Firebase Project ID: `chatconnect-caf73`.
4. Save.

## 3. Create the Private Storage Bucket (Zero-Trust SQL)
1. In Supabase Dashboard, go to **SQL Editor**.
2. Paste and run the entire contents of [storage_setup.sql](storage_setup.sql).
   - This does **not** alter `storage.objects` or change ownership.
   - It ensures `chat-attachments` is **Private** (`public = false`) with **no** permissive client policies.

## 4. Create a Firebase Service Account Key (Server-Side Secret ONLY)
1. Open [Firebase Console](https://console.firebase.google.com/) -> Project `chatconnect-caf73` -> **Project Settings -> Service accounts**.
2. Click **Generate new private key** and download the JSON file.
3. The default Firebase Admin SDK service account already has access to Identity Toolkit (for role claims) and Firestore (for membership/block/message checks).
4. **Do NOT commit this file to git** and **do NOT add it to Flutter/Android assets**.

## 5. Deploy Both Edge Functions
Using the Supabase CLI (free):

```bash
supabase login
supabase link --project-ref <YOUR_PROJECT_REF>

# Set server-side secrets (never exposed to Flutter)
supabase secrets set FIREBASE_PROJECT_ID=chatconnect-caf73
supabase secrets set FIREBASE_SERVICE_ACCOUNT_JSON="$(cat path/to/service-account.json)"

# Deploy with --no-verify-jwt because both functions cryptographically verify
# the caller's Firebase ID token themselves against Google's public JWKS.
supabase functions deploy provision-firebase-role --no-verify-jwt
supabase functions deploy storage-authorize --no-verify-jwt
```

Delete the local downloaded service-account JSON file after uploading the secret.

## 6. Configure Flutter (`--dart-define`)
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://<YOUR_PROJECT_REF>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<YOUR_PUBLISHABLE_OR_ANON_KEY>
```

## 7. Security Model Summary
- **No fabricated `chatId` bypass:** `storage-authorize` queries Firestore REST (`chats/{chatId}`) directly and confirms the chat exists and `callerUid` (from verified JWT `sub`) is in `participants`.
- **Block enforcement:** Uploads are rejected if either participant exists in `blockedUsers`.
- **Immutable & sender-only:** Upload paths are built server-side (`chats/{chatId}/{callerUid}/{messageId}/{sanitizedFileName}`) with `upsert: false`. Only the uploader can delete, and only if no other active message references the object.
- **No public URLs:** Download URLs are signed, short-lived (5 minutes), and issued only after live Firestore membership and non-deleted checks.
