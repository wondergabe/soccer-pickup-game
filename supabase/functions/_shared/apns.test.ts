import { assertEquals, assertMatch } from "jsr:@std/assert@1";
import { notificationPayload, providerJWT } from "./apns.ts";

Deno.test("APNs payload carries only routing and server-provided display fields", () => {
  const payload = notificationPayload({
    deviceToken: "abc",
    environment: "sandbox",
    title: "A spot opened",
    body: "Pay within 10 minutes.",
    eventType: "waitlist_offer",
    matchId: "1d0b9b82-77d5-4d4e-b88e-6c356b22e449",
  });

  assertEquals(payload, {
    aps: {
      alert: { title: "A spot opened", body: "Pay within 10 minutes." },
      sound: "default",
      "thread-id": "match-1d0b9b82-77d5-4d4e-b88e-6c356b22e449",
    },
    event_type: "waitlist_offer",
    match_id: "1d0b9b82-77d5-4d4e-b88e-6c356b22e449",
  });
});

Deno.test("provider JWT is ES256 and contains Apple team claims", async () => {
  const keys = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = new Uint8Array(
    await crypto.subtle.exportKey("pkcs8", keys.privateKey),
  );
  let binary = "";
  for (const byte of pkcs8) binary += String.fromCharCode(byte);
  const privateKey = [
    "-----BEGIN PRIVATE KEY-----",
    btoa(binary),
    "-----END PRIVATE KEY-----",
  ].join("\n");

  const token = await providerJWT(
    { keyId: "ABC123DEFG", teamId: "QGPQ468D32", privateKey },
    1_785_000_000_000,
  );
  const [header, claims, signature] = token.split(".");

  assertEquals(JSON.parse(decodeBase64URL(header)), {
    alg: "ES256",
    kid: "ABC123DEFG",
  });
  assertEquals(JSON.parse(decodeBase64URL(claims)), {
    iss: "QGPQ468D32",
    iat: 1_785_000_000,
  });
  assertMatch(signature, /^[A-Za-z0-9_-]+$/);
});

function decodeBase64URL(value: string): string {
  const base64 = value.replaceAll("-", "+").replaceAll("_", "/")
    .padEnd(Math.ceil(value.length / 4) * 4, "=");
  return atob(base64);
}
