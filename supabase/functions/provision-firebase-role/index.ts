import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@5.9.6";

const GOOGLE_JWKS_URL = new URL(
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com",
);
const FIREBASE_JWKS = createRemoteJWKSet(GOOGLE_JWKS_URL);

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

function jsonResponse(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function parseServiceAccount(): ServiceAccount {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!raw) {
    throw new Error("Missing FIREBASE_SERVICE_ACCOUNT_JSON secret.");
  }
  const parsed = JSON.parse(raw) as Partial<ServiceAccount>;
  if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
    throw new Error("Invalid FIREBASE_SERVICE_ACCOUNT_JSON format.");
  }
  return parsed as ServiceAccount;
}

/**
 * Verifies a Firebase ID token against Google's public JWKS and enforces
 * issuer, audience (project_id), non-empty sub (UID), and expiration.
 */
async function verifyFirebaseIdToken(
  token: string,
  expectedProjectId: string,
): Promise<{ uid: string; claims: Record<string, unknown> }> {
  const { payload } = await jwtVerify(token, FIREBASE_JWKS, {
    issuer: `https://securetoken.google.com/${expectedProjectId}`,
    audience: expectedProjectId,
    algorithms: ["RS256"],
  });

  const uid = payload.sub;
  if (!uid || typeof uid !== "string" || uid.length > 128) {
    throw new Error("Invalid Firebase token subject.");
  }

  return { uid, claims: payload as Record<string, unknown> };
}

/**
 * Exchanges the Firebase service account private key for a short-lived
 * Google OAuth2 access token scoped to Firebase Identity Toolkit.
 * Uses pure WebCrypto/jose (no heavy firebase-admin SDK needed on Edge).
 */
async function getGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const privateKey = await importPKCS8(sa.private_key, "RS256");

  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/identitytoolkit",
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
    const errText = await resp.text();
    throw new Error(`Google OAuth token exchange failed: ${resp.status} ${errText}`);
  }
  const data = (await resp.json()) as { access_token?: string };
  if (!data.access_token) {
    throw new Error("Google OAuth response did not include access_token.");
  }
  return data.access_token;
}

/**
 * Reads existing Firebase customAttributes for [uid] so we preserve all
 * existing custom claims while adding `role: "authenticated"`.
 */
async function getExistingCustomClaims(
  projectId: string,
  accessToken: string,
  uid: string,
): Promise<Record<string, unknown>> {
  const url =
    `https://identitytoolkit.googleapis.com/v1/projects/${projectId}/accounts:lookup`;
  const resp = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ localId: [uid] }),
  });

  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Identity Toolkit lookup failed: ${resp.status} ${errText}`);
  }

  const data = (await resp.json()) as {
    users?: Array<{ customAttributes?: string }>;
  };
  const rawAttrs = data.users?.[0]?.customAttributes;
  if (!rawAttrs) return {};

  try {
    const parsed = JSON.parse(rawAttrs);
    return typeof parsed === "object" && parsed !== null
      ? (parsed as Record<string, unknown>)
      : {};
  } catch {
    return {};
  }
}

async function setCustomClaims(
  projectId: string,
  accessToken: string,
  uid: string,
  claims: Record<string, unknown>,
): Promise<void> {
  const url =
    `https://identitytoolkit.googleapis.com/v1/projects/${projectId}/accounts:update`;
  const resp = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      localId: uid,
      customAttributes: JSON.stringify(claims),
    }),
  });

  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Identity Toolkit update failed: ${resp.status} ${errText}`);
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResponse({ error: "Missing Bearer Firebase ID token." }, 401);
    }
    const idToken = authHeader.slice("Bearer ".length).trim();
    if (!idToken) {
      return jsonResponse({ error: "Empty Firebase ID token." }, 401);
    }

    const sa = parseServiceAccount();
    const expectedProjectId =
      Deno.env.get("FIREBASE_PROJECT_ID") ?? sa.project_id;

    // 1. Verify caller's Firebase ID token cryptographically.
    //    The UID is ALWAYS derived from the verified JWT `sub` claim — never from request body.
    const { uid, claims } = await verifyFirebaseIdToken(
      idToken,
      expectedProjectId,
    );

    // 2. If `role: "authenticated"` is already present, return early (zero Admin writes).
    if (claims.role === "authenticated") {
      return jsonResponse({
        ok: true,
        uid,
        role: "authenticated",
        alreadyProvisioned: true,
      });
    }

    // 3. Exchange service account key for short-lived Identity Toolkit token.
    const googleAccessToken = await getGoogleAccessToken(sa);

    // 4. Preserve all existing custom claims, only setting `role: "authenticated"`.
    const existingClaims = await getExistingCustomClaims(
      expectedProjectId,
      googleAccessToken,
      uid,
    );
    const updatedClaims: Record<string, unknown> = {
      ...existingClaims,
      role: "authenticated",
    };

    // Enforce Firebase's 1000-byte customAttributes limit before updating.
    if (new TextEncoder().encode(JSON.stringify(updatedClaims)).length > 1000) {
      return jsonResponse(
        { error: "Custom claims payload exceeds Firebase 1000-byte limit." },
        400,
      );
    }

    await setCustomClaims(
      expectedProjectId,
      googleAccessToken,
      uid,
      updatedClaims,
    );

    return jsonResponse({
      ok: true,
      uid,
      role: "authenticated",
      alreadyProvisioned: false,
    });
  } catch (err) {
    const message = err instanceof Error ? err.message : "Unauthorized";
    console.error("provision-firebase-role error:", message);
    return jsonResponse(
      { error: "Unable to verify token or provision role claim." },
      401,
    );
  }
});
