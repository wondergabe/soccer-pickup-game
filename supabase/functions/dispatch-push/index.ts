// Claims durable notification-outbox rows and delivers them directly to APNs.
// Invoked by pg_cron with the same Vault-backed secret as the minimum-player
// enforcer. APNs credentials live only in Supabase Function secrets.

import { type APNsConfig, sendAPNs } from "../_shared/apns.ts";
import { serviceClient } from "../_shared/supabase.ts";

interface OutboxRow {
  id: number;
  recipient_user_id: string;
  event_type: string;
  match_id: string | null;
  title: string;
  body: string;
  expires_at: string | null;
}

interface DeviceRow {
  id: string;
  user_id: string;
  device_token: string;
  environment: "sandbox" | "production";
  bundle_id: string;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const admin = serviceClient();
  const suppliedSecret = req.headers.get("x-cron-secret") ?? "";
  const { data: authorized, error: authError } = await admin.rpc(
    "verify_minimum_enforcer_secret",
    { p_secret: suppliedSecret },
  );
  if (authError) return json({ error: "Authorization check failed." }, 500);
  if (authorized !== true) return json({ error: "Forbidden." }, 403);

  const config = readConfig();
  if (!config) {
    return json({
      error:
        "APNs is not configured. Set APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY, and APNS_BUNDLE_ID.",
    }, 503);
  }

  const { data: claimed, error: claimError } = await admin.rpc(
    "claim_push_notifications",
    { p_limit: 50 },
  );
  if (claimError) return json({ error: claimError.message }, 500);

  const notifications = (claimed ?? []) as OutboxRow[];
  if (notifications.length === 0) {
    return json({ processed: 0, delivered: 0, failed: 0 });
  }

  const recipients = [
    ...new Set(notifications.map((row) => row.recipient_user_id)),
  ];
  const { data: deviceData, error: deviceError } = await admin
    .from("push_devices")
    .select("id,user_id,device_token,environment,bundle_id")
    .in("user_id", recipients)
    .eq("bundle_id", config.bundleId)
    .is("disabled_at", null);
  if (deviceError) return json({ error: deviceError.message }, 500);

  const devices = (deviceData ?? []) as DeviceRow[];
  const devicesByUser = new Map<string, DeviceRow[]>();
  for (const device of devices) {
    const current = devicesByUser.get(device.user_id) ?? [];
    current.push(device);
    devicesByUser.set(device.user_id, current);
  }
  let deliveredTotal = 0;
  let failed = 0;

  for (const notification of notifications) {
    const recipientDevices =
      devicesByUser.get(notification.recipient_user_id) ?? [];
    let delivered = 0;
    let retryable = false;
    const errors: string[] = [];

    for (const device of recipientDevices) {
      try {
        const result = await sendAPNs(config, {
          deviceToken: device.device_token,
          environment: device.environment,
          title: notification.title,
          body: notification.body,
          eventType: notification.event_type,
          matchId: notification.match_id,
          expiresAt: notification.expires_at,
        });
        if (result.ok) {
          delivered += 1;
        } else {
          retryable ||= result.retryable;
          errors.push(result.reason ?? `HTTP ${result.status}`);
          if (result.invalidToken) {
            await admin.from("push_devices")
              .update({ disabled_at: new Date().toISOString() })
              .eq("id", device.id);
          }
        }
      } catch (error) {
        retryable = true;
        errors.push(String((error as { message?: string })?.message ?? error));
      }
    }

    const errorMessage = recipientDevices.length === 0
      ? "No active devices"
      : errors.join("; ").slice(0, 1000) || null;
    const { error: finishError } = await admin.rpc("finish_push_notification", {
      p_id: notification.id,
      p_delivered_device_count: delivered,
      p_retryable: retryable,
      p_error: errorMessage,
    });
    if (finishError) {
      console.error(
        "Could not finish notification",
        notification.id,
        finishError.message,
      );
      failed += 1;
      continue;
    }
    deliveredTotal += delivered;
    if (delivered === 0 && recipientDevices.length > 0) failed += 1;
  }

  return json({
    processed: notifications.length,
    delivered: deliveredTotal,
    failed,
  }, failed > 0 ? 207 : 200);
});

function readConfig(): APNsConfig | null {
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const privateKey = Deno.env.get("APNS_PRIVATE_KEY");
  const bundleId = Deno.env.get("APNS_BUNDLE_ID");
  if (!keyId || !teamId || !privateKey || !bundleId) return null;
  return { keyId, teamId, privateKey, bundleId };
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
