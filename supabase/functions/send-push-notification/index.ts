import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@5.9.6";

const GOOGLE_JWKS_URL = new URL(
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
);
const FIREBASE_JWKS = createRemoteJWKSet(GOOGLE_JWKS_URL);

const MAX_BODY_CHARS = 180;
const MAX_CHAT_ID_LEN = 260;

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

interface PushRequestBody {
  chatId?: unknown;
  messageId?: unknown;
  previewText?: unknown;
  messageType?: unknown;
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
 * scoped to Firestore reads/token cleanup + FCM HTTP v1 sending.
 */
async function getGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const privateKey = await importPKCS8(sa.private_key, "RS256");

  const assertion = await new SignJWT({
    scope: [
      "https://www.googleapis.com/auth/datastore",
      "https://www.googleapis.com/auth/firebase.messaging",
    ].join(" "),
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

function getStringField(doc: FirestoreDocument | null, key: string): string {
  const value = doc?.fields?.[key]?.stringValue;
  return typeof value === "string" ? value : "";
}

function getBoolField(doc: FirestoreDocument | null, key: string): boolean {
  return doc?.fields?.[key]?.booleanValue === true;
}

function getStringArrayField(
  doc: FirestoreDocument | null,
  key: string,
): string[] {
  const values = (
    doc?.fields?.[key]?.arrayValue as
      | { values?: Array<{ stringValue?: unknown }> }
      | undefined
  )?.values;
  if (!Array.isArray(values)) return [];
  return values
    .map((v) => v?.stringValue)
    .filter((v): v is string => typeof v === "string" && v.length > 0);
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

async function listFirestoreDocs(
  projectId: string,
  accessToken: string,
  collectionPath: string,
): Promise<FirestoreDocument[]> {
  const encodedPath = collectionPath
    .split("/")
    .map(encodeURIComponent)
    .join("/");
  const url =
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/${encodedPath}`;
  const resp = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (resp.status === 404) return [];
  if (!resp.ok) return [];
  const data = (await resp.json()) as { documents?: FirestoreDocument[] };
  return Array.isArray(data.documents) ? data.documents : [];
}

async function deleteFirestoreDocByFullName(
  accessToken: string,
  fullName: string,
): Promise<void> {
  try {
    await fetch(`https://firestore.googleapis.com/v1/${fullName}`, {
      method: "DELETE",
      headers: { Authorization: `Bearer ${accessToken}` },
    });
  } catch {
    // Best-effort cleanup for stale FCM tokens.
  }
}

async function isBlockedBetween(
  projectId: string,
  accessToken: string,
  uidA: string,
  uidB: string,
): Promise<boolean> {
  const [aBlocksB, bBlocksA] = await Promise.all([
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
  return aBlocksB !== null || bBlocksA !== null;
}

function buildNotificationBody(
  messageType: string,
  previewText: string,
): string {
  const trimmed = previewText.trim().slice(0, MAX_BODY_CHARS);
  if (trimmed.length > 0) return trimmed;
  switch (messageType) {
    case "image":
      return "📷 Photo";
    case "file":
      return "📎 Attachment";
    case "voice":
      return "🎤 Voice message";
    default:
      return "New message";
  }
}

function isUnregisteredFcmError(status: number, bodyText: string): boolean {
  if (status === 404) return true;
  return (
    bodyText.includes("UNREGISTERED") ||
    bodyText.includes("registration-token-not-registered")
  );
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
      return jsonResponse({ error: "Missing Authorization header." }, 401);
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
      return jsonResponse({ error: "Empty Authorization token." }, 401);
    }

    const sa = parseServiceAccount();
    const callerUid = await verifyFirebaseIdToken(idToken, sa.project_id);

    const payload = (await req.json()) as PushRequestBody;
    const chatId = typeof payload.chatId === "string" ? payload.chatId.trim() : "";
    const messageId =
      typeof payload.messageId === "string" ? payload.messageId.trim() : "";
    const messageType =
      typeof payload.messageType === "string" ? payload.messageType.trim() : "text";
    const previewText =
      typeof payload.previewText === "string" ? payload.previewText : "";

    if (
      !chatId ||
      chatId.length > MAX_CHAT_ID_LEN ||
      chatId.includes("/") ||
      chatId.includes("..")
    ) {
      return jsonResponse({ error: "Invalid chatId." }, 400);
    }

    const accessToken = await getGoogleAccessToken(sa);

    // 1. Verify chat exists and caller is a real participant.
    const chatDoc = await fetchFirestoreDoc(
      sa.project_id,
      accessToken,
      `chats/${chatId}`,
    );
    if (!chatDoc) {
      return jsonResponse({ error: "Chat not found." }, 404);
    }
    const participants = getStringArrayField(chatDoc, "participants");
    if (!participants.includes(callerUid)) {
      return jsonResponse({ error: "Forbidden." }, 403);
    }

    const isGroup = getBoolField(chatDoc, "isGroup");
    const recipientUids = participants.filter((uid) => uid !== callerUid);
    if (recipientUids.length === 0) {
      return jsonResponse({ sent: 0, failed: 0, pruned: 0 });
    }

    // 2. For 1-on-1 chats, never notify across a block.
    if (!isGroup && recipientUids.length === 1) {
      const blocked = await isBlockedBetween(
        sa.project_id,
        accessToken,
        callerUid,
        recipientUids[0],
      );
      if (blocked) {
        return jsonResponse({ sent: 0, failed: 0, pruned: 0 });
      }
    }

    // 3. Resolve sender display name from authoritative public profile.
    const senderProfile = await fetchFirestoreDoc(
      sa.project_id,
      accessToken,
      `publicProfiles/${callerUid}`,
    );
    const senderName = getStringField(senderProfile, "name") || "ChatConnect";
    const groupName = isGroup ? getStringField(chatDoc, "groupName") : "";

    const title = isGroup && groupName ? groupName : senderName;
    const rawBody = buildNotificationBody(messageType, previewText);
    const body = isGroup && groupName ? `${senderName}: ${rawBody}` : rawBody;

    // 4. Collect recipient tokens & send via FCM HTTP v1 API.
    const fcmEndpoint =
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

    let sent = 0;
    let failed = 0;
    let pruned = 0;

    await Promise.all(
      recipientUids.map(async (recipientUid) => {
        const tokenDocs = await listFirestoreDocs(
          sa.project_id,
          accessToken,
          `users/${recipientUid}/fcmTokens`,
        );

        await Promise.all(
          tokenDocs.map(async (doc) => {
            const token = getStringField(doc, "token");
            if (!token) return;

            const fcmResp = await fetch(fcmEndpoint, {
              method: "POST",
              headers: {
                Authorization: `Bearer ${accessToken}`,
                "Content-Type": "application/json",
              },
              body: JSON.stringify({
                message: {
                  token,
                  data: {
                    title,
                    body,
                    chatId,
                    messageId,
                    senderId: callerUid,
                    isGroup: isGroup ? "true" : "false",
                    peerName: isGroup ? groupName : senderName,
                  },
                  android: {
                    priority: "high",
                  },
                  apns: {
                    payload: {
                      aps: {
                        alert: {
                          title,
                          body,
                        },
                        sound: "default",
                      },
                    },
                  },
                },
              }),
            });

            if (fcmResp.ok) {
              sent += 1;
              return;
            }

            failed += 1;
            const errText = await fcmResp.text();
            if (isUnregisteredFcmError(fcmResp.status, errText) && doc.name) {
              await deleteFirestoreDocByFullName(accessToken, doc.name);
              pruned += 1;
            }
          }),
        );
      }),
    );

    return jsonResponse({ sent, failed, pruned });
  } catch (err) {
    console.error("send-push-notification error:", err);
    const message = err instanceof Error ? err.message : "Internal error.";
    return jsonResponse({ error: message }, 500);
  }
});
