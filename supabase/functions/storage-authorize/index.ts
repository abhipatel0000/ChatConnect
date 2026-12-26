import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.49.1";
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@5.9.6";

const GOOGLE_JWKS_URL = new URL(
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
);
const FIREBASE_JWKS = createRemoteJWKSet(GOOGLE_JWKS_URL);

const BUCKET = "chat-attachments";
const AVATAR_BUCKET = "profile-photos";
const SIGNED_DOWNLOAD_TTL_SECONDS = 300; // 5 minutes

const ALLOWED_IMAGE_MIME = new Set(["image/jpeg", "image/png", "image/webp"]);
const MAX_AVATAR_BYTES = 2 * 1024 * 1024;
const ALLOWED_FILE_MIME = new Set([
  "application/pdf",
  "application/msword",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.ms-excel",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "text/plain",
  "text/csv",
]);
const ALLOWED_VOICE_MIME = new Set([
  "audio/mp4",
  "audio/m4a",
  "audio/aac",
  "audio/x-m4a",
]);

const MAX_IMAGE_BYTES = 5 * 1024 * 1024;
const MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;
const MAX_VOICE_BYTES = 5 * 1024 * 1024;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri?: string;
}

interface FirestoreDocument {
  name?: string;
  fields?: Record<string, Record<string, unknown>>;
}

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function parseServiceAccount(): ServiceAccount {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!raw) throw new Error("Missing FIREBASE_SERVICE_ACCOUNT_JSON secret.");
  const parsed = JSON.parse(raw) as Partial<ServiceAccount>;
  if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
    throw new Error("Invalid FIREBASE_SERVICE_ACCOUNT_JSON format.");
  }
  return parsed as ServiceAccount;
}

function getSupabaseAdmin() {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) {
    throw new Error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY.");
  }
  return createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/**
 * Cryptographically verifies Firebase ID token against Google's public JWKS.
 * Always derives callerUid from verified `sub` claim.
 */
async function verifyFirebaseIdToken(
  token: string,
  expectedProjectId: string,
): Promise<string> {
  const { payload } = await jwtVerify(token, FIREBASE_JWKS, {
    issuer: `https://securetoken.google.com/${expectedProjectId}`,
    audience: expectedProjectId,
    algorithms: ["RS256"],
  });
  const uid = payload.sub;
  if (!uid || typeof uid !== "string" || uid.length > 128) {
    throw new Error("Invalid Firebase token subject.");
  }
  return uid;
}

/**
 * Exchanges Firebase service account key for a short-lived Google OAuth2 token
 * scoped to read-only Firestore verification (`datastore`).
 */
async function getGoogleFirestoreAccessToken(
  sa: ServiceAccount,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const privateKey = await importPKCS8(sa.private_key, "RS256");

  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/datastore",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setSubject(sa.client_email)
    .setAudience(tokenUri)
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(privateKey);

  const resp = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!resp.ok) {
    throw new Error(`Google OAuth failed (${resp.status}).`);
  }
  const data = (await resp.json()) as { access_token?: string };
  if (!data.access_token) {
    throw new Error("Google OAuth missing access_token.");
  }
  return data.access_token;
}

async function fetchFirestoreDoc(
  projectId: string,
  accessToken: string,
  documentPath: string,
): Promise<FirestoreDocument | null> {
  const encodedPath = documentPath
    .split("/")
    .map(encodeURIComponent)
    .join("/");
  const url =
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/${encodedPath}`;
  const resp = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (resp.status === 404) return null;
  if (!resp.ok) {
    throw new Error(`Firestore read failed (${resp.status}).`);
  }
  return (await resp.json()) as FirestoreDocument;
}

function getStringArrayField(
  doc: FirestoreDocument,
  field: string,
): string[] {
  const arr = doc.fields?.[field]?.arrayValue as
    | { values?: Array<{ stringValue?: string }> }
    | undefined;
  return (arr?.values ?? [])
    .map((v) => v.stringValue)
    .filter((v): v is string => typeof v === "string" && v.length > 0);
}

function getStringField(
  doc: FirestoreDocument,
  field: string,
): string | null {
  const val = doc.fields?.[field]?.stringValue;
  return typeof val === "string" ? val : null;
}

function getBoolField(doc: FirestoreDocument, field: string): boolean {
  return doc.fields?.[field]?.booleanValue === true;
}

function sanitizeFileName(raw: string): string {
  let name = raw.replace(/\\/g, "/").split("/").pop()?.trim() ?? "";
  name = name.replace(/\.\./g, "");
  name = name.replace(/[^a-zA-Z0-9._-]/g, "_").replace(/_+/g, "_");
  if (!name || name === "." || name === "_") return "attachment";
  if (name.length > 120) {
    const dot = name.lastIndexOf(".");
    if (dot > 0 && name.length - dot <= 10) {
      const ext = name.substring(dot);
      name = `${name.substring(0, 120 - ext.length)}${ext}`;
    } else {
      name = name.substring(0, 120);
    }
  }
  return name;
}

function isSafeId(value: string): boolean {
  return (
    value.length >= 1 &&
    value.length <= 160 &&
    /^[a-zA-Z0-9_-]+$/.test(value)
  );
}

function parseStoragePath(storagePath: string): {
  chatId: string;
  senderUid: string;
  messageId: string;
  fileName: string;
} | null {
  if (!storagePath || storagePath.includes("..") || storagePath.length > 512) {
    return null;
  }
  const parts = storagePath.split("/");
  if (parts.length !== 5 || parts[0] !== "chats") return null;
  const [, chatId, senderUid, messageId, fileName] = parts;
  if (!chatId || !senderUid || !messageId || !fileName) return null;
  if (!isSafeId(chatId) || !isSafeId(senderUid) || !isSafeId(messageId)) {
    return null;
  }
  return { chatId, senderUid, messageId, fileName };
}

interface ChatMembership {
  participants: string[];
  isGroup: boolean;
}

/**
 * Verifies real Firestore chat document existence and caller membership
 * for both 1-on-1 chats (exactly 2 participants) and group chats (isGroup == true).
 */
async function verifyChatMembership(
  projectId: string,
  accessToken: string,
  chatId: string,
  callerUid: string,
): Promise<ChatMembership | null> {
  const chatDoc = await fetchFirestoreDoc(
    projectId,
    accessToken,
    `chats/${chatId}`,
  );
  if (!chatDoc) return null;
  const isGroup = getBoolField(chatDoc, "isGroup");
  const participants = getStringArrayField(chatDoc, "participants");
  if (isGroup) {
    if (participants.length < 1) return null;
  } else {
    if (participants.length !== 2) return null;
  }
  if (!participants.includes(callerUid)) return null;
  return { participants, isGroup };
}

async function isChatBlocked(
  projectId: string,
  accessToken: string,
  uidA: string,
  uidB: string,
): Promise<boolean> {
  const [blockA, blockB] = await Promise.all([
    fetchFirestoreDoc(
      projectId,
      accessToken,
      `users/${uidA}/blockedUsers/${uidB}`,
    ),
    fetchFirestoreDoc(
      projectId,
      accessToken,
      `users/${uidB}/blockedUsers/${uidA}`,
    ),
  ]);
  return blockA !== null || blockB !== null;
}

/**
 * Checks whether any OTHER active (non-deleted) message in `chatId` references
 * `storagePath` before allowing deletion.
 */
async function isStoragePathReferencedByOtherMessage(
  projectId: string,
  accessToken: string,
  chatId: string,
  storagePath: string,
  excludingMessageId: string,
): Promise<boolean> {
  const url =
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/chats/${encodeURIComponent(chatId)}:runQuery`;
  const resp = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "messages" }],
        where: {
          fieldFilter: {
            field: { fieldPath: "storagePath" },
            op: "EQUAL",
            value: { stringValue: storagePath },
          },
        },
      },
    }),
  });
  if (!resp.ok) {
    // Fail safe: refuse deletion if reference check fails.
    return true;
  }
  const rows = (await resp.json()) as Array<{ document?: FirestoreDocument }>;
  for (const row of rows) {
    const doc = row.document;
    if (!doc?.name) continue;
    const docId = doc.name.split("/").pop();
    if (docId === excludingMessageId) continue;
    const isDeleted = getBoolField(doc, "isDeleted");
    const uploadStatus = getStringField(doc, "uploadStatus");
    if (!isDeleted && uploadStatus !== "deleted") {
      return true;
    }
  }
  return false;
}

function extractAvatarStoragePath(raw: string): string | null {
  if (!raw || raw.includes("..")) return null;
  let candidate = raw.trim();
  const publicMarker = `/storage/v1/object/public/${AVATAR_BUCKET}/`;
  const idx = candidate.indexOf(publicMarker);
  if (idx !== -1) {
    candidate = candidate.slice(idx + publicMarker.length);
    const queryIdx = candidate.indexOf("?");
    if (queryIdx !== -1) candidate = candidate.slice(0, queryIdx);
  }
  const parts = candidate.split("/");
  if (parts.length !== 3 || parts[0] !== "avatars") return null;
  const [, ownerUid, fileName] = parts;
  if (!isSafeId(ownerUid) || !fileName || fileName.length > 128) return null;
  if (!/^[a-zA-Z0-9._-]+$/.test(fileName)) return null;
  return candidate;
}

function extensionForImageMime(mimeType: string): string {
  if (mimeType === "image/png") return "png";
  if (mimeType === "image/webp") return "webp";
  return "jpg";
}

function validateUploadMetadata(
  messageType: string,
  mimeType: string,
  fileSize: number,
): string | null {
  if (!Number.isInteger(fileSize) || fileSize <= 0) {
    return "Invalid file size.";
  }
  if (messageType === "image") {
    if (!ALLOWED_IMAGE_MIME.has(mimeType)) return "Unsupported image MIME type.";
    if (fileSize > MAX_IMAGE_BYTES) return "Image exceeds 5 MB limit.";
    return null;
  }
  if (messageType === "file") {
    if (!ALLOWED_FILE_MIME.has(mimeType)) return "Unsupported document MIME type.";
    if (fileSize > MAX_DOCUMENT_BYTES) return "Document exceeds 10 MB limit.";
    return null;
  }
  if (messageType === "voice") {
    if (!ALLOWED_VOICE_MIME.has(mimeType)) return "Unsupported audio MIME type.";
    if (fileSize > MAX_VOICE_BYTES) return "Voice note exceeds 5 MB limit.";
    return null;
  }
  return "Invalid messageType.";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed." }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResponse({ error: "Missing Firebase ID token." }, 401);
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
      return jsonResponse({ error: "Empty Firebase ID token." }, 401);
    }

    const sa = parseServiceAccount();
    const projectId = Deno.env.get("FIREBASE_PROJECT_ID") ?? sa.project_id;
    const callerUid = await verifyFirebaseIdToken(idToken, projectId);

    const body = (await req.json()) as Record<string, unknown>;
    const action = typeof body.action === "string" ? body.action : "";
    const supabase = getSupabaseAdmin();

    // --- Profile photo upload/delete (authenticated owner-only, public read) ---
    if (action === "avatar_upload") {
      const mimeType = typeof body.mimeType === "string" ? body.mimeType : "";
      const fileSize = typeof body.fileSize === "number" ? body.fileSize : 0;

      if (!ALLOWED_IMAGE_MIME.has(mimeType)) {
        return jsonResponse({ error: "Unsupported profile photo MIME type." }, 400);
      }
      if (!Number.isInteger(fileSize) || fileSize <= 0 || fileSize > MAX_AVATAR_BYTES) {
        return jsonResponse({ error: "Profile photo must be between 1 byte and 2 MB." }, 400);
      }

      const ext = extensionForImageMime(mimeType);
      const uniqueId = `${Date.now()}_${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
      const canonicalPath = `avatars/${callerUid}/${uniqueId}.${ext}`;

      const { data, error } = await supabase.storage
        .from(AVATAR_BUCKET)
        .createSignedUploadUrl(canonicalPath, { upsert: false });

      if (error || !data?.signedUrl) {
        return jsonResponse(
          { error: "Unable to issue profile photo upload authorization." },
          500,
        );
      }

      const { data: publicUrlData } = supabase.storage
        .from(AVATAR_BUCKET)
        .getPublicUrl(canonicalPath);

      return jsonResponse({
        ok: true,
        storagePath: canonicalPath,
        signedUrl: data.signedUrl,
        token: data.token,
        photoUrl: publicUrlData.publicUrl,
      });
    }

    if (action === "avatar_delete") {
      const rawTarget =
        typeof body.storagePath === "string" && body.storagePath.trim().length > 0
          ? body.storagePath
          : (typeof body.photoUrl === "string" ? body.photoUrl : "");
      const parsedPath = extractAvatarStoragePath(rawTarget);
      if (!parsedPath) {
        return jsonResponse({ error: "Invalid avatar path or URL." }, 400);
      }
      const ownerUid = parsedPath.split("/")[1];
      if (ownerUid !== callerUid) {
        return jsonResponse(
          { error: "Forbidden: only the owner can delete this profile photo." },
          403,
        );
      }
      const { error } = await supabase.storage
        .from(AVATAR_BUCKET)
        .remove([parsedPath]);
      if (error) {
        return jsonResponse({ error: "Unable to delete profile photo." }, 500);
      }
      return jsonResponse({ ok: true, deleted: true });
    }

    const googleToken = await getGoogleFirestoreAccessToken(sa);

    if (action === "upload") {
      const chatId = typeof body.chatId === "string" ? body.chatId : "";
      const messageId = typeof body.messageId === "string" ? body.messageId : "";
      const messageType =
        typeof body.messageType === "string" ? body.messageType : "";
      const rawFileName = typeof body.fileName === "string" ? body.fileName : "";
      const mimeType = typeof body.mimeType === "string" ? body.mimeType : "";
      const fileSize = typeof body.fileSize === "number" ? body.fileSize : 0;

      if (!isSafeId(chatId) || !isSafeId(messageId)) {
        return jsonResponse({ error: "Invalid chatId or messageId." }, 400);
      }

      const metaError = validateUploadMetadata(messageType, mimeType, fileSize);
      if (metaError) {
        return jsonResponse({ error: metaError }, 400);
      }

      const membership = await verifyChatMembership(
        projectId,
        googleToken,
        chatId,
        callerUid,
      );
      if (!membership) {
        return jsonResponse(
          { error: "Forbidden: not a member of this Firestore chat." },
          403,
        );
      }

      if (!membership.isGroup) {
        const blocked = await isChatBlocked(
          projectId,
          googleToken,
          membership.participants[0],
          membership.participants[1],
        );
        if (blocked) {
          return jsonResponse(
            { error: "Forbidden: conversation is blocked." },
            403,
          );
        }
      }

      const safeFileName = sanitizeFileName(rawFileName);
      // Canonical path built server-side from verified callerUid — client cannot spoof senderUid.
      const canonicalPath =
        `chats/${chatId}/${callerUid}/${messageId}/${safeFileName}`;

      const { data, error } = await supabase.storage
        .from(BUCKET)
        .createSignedUploadUrl(canonicalPath, { upsert: false });

      if (error || !data) {
        if (error?.message?.toLowerCase().includes("already exists")) {
          return jsonResponse({
            ok: true,
            alreadyExists: true,
            storagePath: canonicalPath,
          });
        }
        return jsonResponse(
          { error: "Unable to issue upload authorization." },
          500,
        );
      }

      return jsonResponse({
        ok: true,
        storagePath: canonicalPath,
        signedUrl: data.signedUrl,
        token: data.token,
      });
    }

    if (action === "download") {
      const storagePath =
        typeof body.storagePath === "string" ? body.storagePath : "";
      const parsed = parseStoragePath(storagePath);
      if (!parsed) {
        return jsonResponse({ error: "Invalid storagePath." }, 400);
      }

      const membership = await verifyChatMembership(
        projectId,
        googleToken,
        parsed.chatId,
        callerUid,
      );
      if (!membership) {
        return jsonResponse(
          { error: "Forbidden: not a member of this Firestore chat." },
          403,
        );
      }

      const msgDoc = await fetchFirestoreDoc(
        projectId,
        googleToken,
        `chats/${parsed.chatId}/messages/${parsed.messageId}`,
      );
      if (!msgDoc) {
        return jsonResponse({ error: "Attachment message not found." }, 404);
      }
      if (
        getBoolField(msgDoc, "isDeleted") ||
        getStringField(msgDoc, "uploadStatus") === "deleted"
      ) {
        return jsonResponse({ error: "Attachment has been deleted." }, 410);
      }
      if (getStringField(msgDoc, "storagePath") !== storagePath) {
        return jsonResponse({ error: "Forbidden: storagePath mismatch." }, 403);
      }

      const { data, error } = await supabase.storage
        .from(BUCKET)
        .createSignedUrl(storagePath, SIGNED_DOWNLOAD_TTL_SECONDS);

      if (error || !data?.signedUrl) {
        return jsonResponse({ error: "Attachment not available." }, 404);
      }

      return jsonResponse({
        ok: true,
        signedUrl: data.signedUrl,
        expiresInSeconds: SIGNED_DOWNLOAD_TTL_SECONDS,
      });
    }

    if (action === "delete") {
      const storagePath =
        typeof body.storagePath === "string" ? body.storagePath : "";
      const parsed = parseStoragePath(storagePath);
      if (!parsed) {
        return jsonResponse({ error: "Invalid storagePath." }, 400);
      }
      if (parsed.senderUid !== callerUid) {
        return jsonResponse(
          { error: "Forbidden: only the uploader can delete this file." },
          403,
        );
      }

      const membership = await verifyChatMembership(
        projectId,
        googleToken,
        parsed.chatId,
        callerUid,
      );
      if (!membership) {
        return jsonResponse(
          { error: "Forbidden: not a member of this Firestore chat." },
          403,
        );
      }

      const referenced = await isStoragePathReferencedByOtherMessage(
        projectId,
        googleToken,
        parsed.chatId,
        storagePath,
        parsed.messageId,
      );
      if (referenced) {
        return jsonResponse(
          { ok: true, deleted: false, reason: "still-referenced" },
          200,
        );
      }

      const { error } = await supabase.storage
        .from(BUCKET)
        .remove([storagePath]);
      if (error) {
        return jsonResponse({ error: "Unable to delete remote object." }, 500);
      }
      return jsonResponse({ ok: true, deleted: true });
    }

    return jsonResponse({ error: "Unsupported action." }, 400);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Unauthorized";
    console.error("storage-authorize error:", message);
    return jsonResponse({ error: "Authorization failed." }, 401);
  }
});
