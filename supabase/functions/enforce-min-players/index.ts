// enforce-min-players
//
// Scheduled (pg_cron, every 15 min). Cancels matches starting within 2 hours that
// are still below their minimum player count, refunding every confirmed payer via
// the same refund-all path as a host cancel and writing a cancellation reason the
// client shows. Auth is a shared secret header (no user context under cron).
//
// Deploy WITHOUT JWT verification:  supabase functions deploy enforce-min-players --no-verify-jwt
// Set CRON_SECRET on the function and pass it as `x-cron-secret` from the cron job.

import { serviceClient, stripe } from "../_shared/supabase.ts";
import { refundAllConfirmed } from "../_shared/payments.ts";

const AUTO_CANCEL_REASON = "Not enough players joined, so this game was cancelled 2 hours before kickoff. You've been fully refunded.";

Deno.serve(async (req) => {
  // Shared-secret gate (constant-ish check; the function is deployed --no-verify-jwt).
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return new Response("Forbidden", { status: 403 });
  }

  const admin = serviceClient();

  const { data: candidates, error } = await admin.rpc("matches_below_minimum");
  if (error) {
    return new Response(JSON.stringify({ error: error.message }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }

  const cancelled: unknown[] = [];
  for (const row of candidates ?? []) {
    const matchId = (row as { match_id: string }).match_id;
    // 1) Refund everyone, 2) then cancel + clean up — same order as a host cancel.
    const summary = await refundAllConfirmed(admin, stripe, matchId);
    const { error: cancelErr } = await admin.rpc("cancel_match_cleanup", {
      p_match_id: matchId,
      p_reason: AUTO_CANCEL_REASON,
    });
    cancelled.push({
      matchId,
      cleanupError: cancelErr?.message ?? null,
      refundedCount: summary.refundedCount,
      failedCount: summary.failedCount,
      results: summary.results,
    });
  }

  return new Response(JSON.stringify({ processed: cancelled.length, cancelled }), {
    headers: { "Content-Type": "application/json" },
  });
});
