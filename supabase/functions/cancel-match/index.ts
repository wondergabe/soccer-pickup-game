// cancel-match
//
// Host/admin-initiated cancellation that refunds every confirmed payer 100% via
// Stripe FIRST, then marks the match cancelled + frees the slot. Per-payment refund
// status is recorded on the ledger; if any refund fails the response is 207 so the
// failure is visible (never swallowed) for follow-up.
//
// Request:  POST { match_id, reason? }   (Authorization: Bearer <jwt>)
// Response: { ok, cancelled, refundedCount, failedCount, results } | { error }

import {
  corsHeaders,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";
import { refundAllConfirmed } from "../_shared/payments.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const { data: auth } = await userClient(authHeader).auth.getUser();
    const user = auth.user;
    if (!user) return json({ error: "Not signed in." }, 401);

    const body = await req.json().catch(() => ({}));
    const matchId = body.match_id ?? body.matchId;
    if (!matchId) return json({ error: "Missing match_id." }, 400);

    const admin = serviceClient();

    const { data: match } = await admin
      .from("matches")
      .select("id, host_id, status")
      .eq("id", matchId)
      .maybeSingle();
    if (!match) return json({ error: "Game not found." }, 404);

    // Authorize: the host, or an admin.
    const { data: profile } = await admin
      .from("profiles").select("is_admin").eq("id", user.id).maybeSingle();
    const isAdmin = profile?.is_admin === true;
    if (match.host_id !== user.id && !isAdmin) {
      return json({ error: "Only the host can cancel this game." }, 403);
    }

    if (match.status === "cancelled") {
      return json({
        ok: true,
        cancelled: true,
        alreadyCancelled: true,
        refundedCount: 0,
        failedCount: 0,
        results: [],
      });
    }

    // 1) Refund everyone first.
    const summary = await refundAllConfirmed(admin, stripe, matchId);

    // 2) Only then cancel + clean up.
    const reason = typeof body.reason === "string" && body.reason.length > 0
      ? body.reason
      : "The host cancelled this game.";
    const { error } = await admin.rpc("cancel_match_cleanup", {
      p_match_id: matchId,
      p_reason: reason,
    });
    if (error) throw error;

    // 207 flags partial refund failure so it isn't lost in a 200.
    return json(
      { ok: true, cancelled: true, reason, ...summary },
      summary.failedCount > 0 ? 207 : 200,
    );
  } catch (e) {
    return json(
      { error: String((e as { message?: string })?.message ?? e) },
      500,
    );
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
