// enforce-min-players
//
// Scheduled (pg_cron, every 15 min). Cancels matches starting within 2 hours that
// are still below their minimum player count, refunding every confirmed payer via
// the same refund-all path as a host cancel and writing a cancellation reason the
// client shows. Auth is a Vault-backed shared secret header (no user context
// under cron); the plaintext secret never lives in source or deploy tooling.
//
// Deploy WITHOUT JWT verification:  supabase functions deploy enforce-min-players --no-verify-jwt
// The migration creates the Vault secret and passes it as `x-cron-secret`.

import { serviceClient, stripe } from "../_shared/supabase.ts";
import { refundAllConfirmed } from "../_shared/payments.ts";

const AUTO_CANCEL_REASON =
  "Not enough players joined, so this game was cancelled 2 hours before kickoff. You've been fully refunded.";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed." }, 405);
  }

  try {
    const admin = serviceClient();
    const providedSecret = req.headers.get("x-cron-secret") ?? "";
    const { data: authorized, error: authError } = await admin.rpc(
      "verify_minimum_enforcer_secret",
      { p_secret: providedSecret },
    );
    if (authError) throw authError;
    if (authorized !== true) return json({ error: "Forbidden." }, 403);

    const { data: candidates, error } = await admin.rpc(
      "matches_below_minimum",
    );
    if (error) throw error;

    const cancelled: unknown[] = [];
    let totalFailures = 0;
    for (const row of candidates ?? []) {
      const matchId = (row as { match_id: string }).match_id;
      // Refund first, then cancel + clean up. Any failed refund remains in the
      // durable ledger and the retry pass below picks it up on the next run.
      const summary = await refundAllConfirmed(admin, stripe, matchId);
      const { error: cancelErr } = await admin.rpc("cancel_match_cleanup", {
        p_match_id: matchId,
        p_reason: AUTO_CANCEL_REASON,
      });
      if (cancelErr) throw cancelErr;
      await admin.from("pricing_events").insert({
        event_name: "game_cancelled_below_minimum",
        match_id: matchId,
        dimensions: {
          refunded_count: summary.refundedCount,
          refund_failure_count: summary.failedCount,
        },
      });
      totalFailures += summary.failedCount;
      cancelled.push({
        matchId,
        refundedCount: summary.refundedCount,
        failedCount: summary.failedCount,
      });
    }

    // Retry incomplete refunds from earlier cancellations. This is what turns a
    // recorded transient Stripe failure into eventual automatic recovery.
    const { data: retryMatches, error: retryError } = await admin.rpc(
      "matches_requiring_refund_retry",
    );
    if (retryError) throw retryError;

    const retried: unknown[] = [];
    const newlyCancelled = new Set(
      (candidates ?? []).map((row: { match_id: string }) => row.match_id),
    );
    for (const row of retryMatches ?? []) {
      const matchId = (row as { match_id: string }).match_id;
      if (newlyCancelled.has(matchId)) continue;
      const summary = await refundAllConfirmed(admin, stripe, matchId);
      totalFailures += summary.failedCount;
      retried.push({
        matchId,
        refundedCount: summary.refundedCount,
        failedCount: summary.failedCount,
      });
    }

    return json(
      {
        processed: cancelled.length,
        retryProcessed: retried.length,
        failedCount: totalFailures,
        cancelled,
        retried,
      },
      totalFailures > 0 ? 207 : 200,
    );
  } catch (e) {
    console.error("minimum-player enforcement failed", e);
    return json(
      { error: String((e as { message?: string })?.message ?? e) },
      500,
    );
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
