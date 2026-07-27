// Minimal token-authenticated Apple Push Notification service client.
// Customer and booking data never lives in this module or in the shipped app:
// the dispatcher passes one Supabase outbox row at a time.

export interface APNsConfig {
  keyId: string;
  teamId: string;
  privateKey: string;
  bundleId: string;
}

export interface APNsMessage {
  deviceToken: string;
  environment: "sandbox" | "production";
  title: string;
  body: string;
  eventType: string;
  matchId?: string | null;
  expiresAt?: string | null;
}

export interface APNsResult {
  ok: boolean;
  status: number;
  reason?: string;
  retryable: boolean;
  invalidToken: boolean;
}

let cachedProviderToken: { value: string; issuedAt: number } | null = null;

export async function sendAPNs(
  config: APNsConfig,
  message: APNsMessage,
): Promise<APNsResult> {
  const providerToken = await providerJWT(config);
  const host = message.environment === "sandbox"
    ? "api.sandbox.push.apple.com"
    : "api.push.apple.com";

  const expiration = message.expiresAt
    ? Math.max(0, Math.floor(new Date(message.expiresAt).getTime() / 1000))
    : Math.floor(Date.now() / 1000) + 24 * 60 * 60;
  const collapseId = `${message.eventType}:${message.matchId ?? "account"}`
    .slice(0, 64);

  const response = await fetch(
    `https://${host}/3/device/${encodeURIComponent(message.deviceToken)}`,
    {
      method: "POST",
      headers: {
        authorization: `bearer ${providerToken}`,
        "apns-topic": config.bundleId,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-expiration": String(expiration),
        "apns-collapse-id": collapseId,
        "content-type": "application/json",
      },
      body: JSON.stringify(notificationPayload(message)),
    },
  );

  if (response.ok) {
    return {
      ok: true,
      status: response.status,
      retryable: false,
      invalidToken: false,
    };
  }

  const error = await response.json().catch(() => ({})) as { reason?: string };
  const reason = error.reason ?? `APNs HTTP ${response.status}`;
  const invalidToken = response.status === 410 ||
    ["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered"].includes(
      reason,
    );
  const retryable = response.status === 429 || response.status >= 500;
  return {
    ok: false,
    status: response.status,
    reason,
    retryable,
    invalidToken,
  };
}

export function notificationPayload(
  message: APNsMessage,
): Record<string, unknown> {
  return {
    aps: {
      alert: { title: message.title, body: message.body },
      sound: "default",
      "thread-id": message.matchId ? `match-${message.matchId}` : "kickr",
    },
    event_type: message.eventType,
    ...(message.matchId ? { match_id: message.matchId } : {}),
  };
}

export async function providerJWT(
  config: Pick<APNsConfig, "keyId" | "teamId" | "privateKey">,
  now = Date.now(),
): Promise<string> {
  const issuedAt = Math.floor(now / 1000);
  if (
    cachedProviderToken && issuedAt - cachedProviderToken.issuedAt < 50 * 60
  ) {
    return cachedProviderToken.value;
  }

  const header = base64URL(JSON.stringify({ alg: "ES256", kid: config.keyId }));
  const claims = base64URL(
    JSON.stringify({ iss: config.teamId, iat: issuedAt }),
  );
  const signingInput = `${header}.${claims}`;
  const key = await importPrivateKey(config.privateKey);
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(signingInput),
  );
  const token = `${signingInput}.${base64URL(new Uint8Array(signature))}`;
  cachedProviderToken = { value: token, issuedAt };
  return token;
}

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const normalized = pem.replaceAll("\\n", "\n");
  const base64 = normalized
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s/g, "");
  if (!base64) {
    throw new Error("APNS_PRIVATE_KEY is not a valid PKCS#8 private key.");
  }

  const bytes = Uint8Array.from(
    atob(base64),
    (character) => character.charCodeAt(0),
  );
  return await crypto.subtle.importKey(
    "pkcs8",
    bytes,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
}

function base64URL(value: string | Uint8Array): string {
  const bytes = typeof value === "string"
    ? new TextEncoder().encode(value)
    : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(
    /=+$/,
    "",
  );
}
