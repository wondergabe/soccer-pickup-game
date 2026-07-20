// leave-paid-match
//
// Lets a player leave a paid game they've confirmed, refunding per a SERVER-SIDE
// refund tier (never a client-supplied amount). Issues the Stripe refund against
// the original PaymentIntent, records it on the ledger, removes the reservation,
// and promotes the waitlist. Every step is idempotent, so the whole thing is safe
// to retry — including after a crash between steps.
//
// Request:  POST { match_id, preview? }   (Authorization: Bearer <jwt>)
// Preview:  { preview: true, tier, percent, refundCents, amountCents, currency, graceUntil }
// Execute:  { ok: true, tier, refundCents, amountCents, currency }

import { computeRefund, refundCents as calcRefundCents } from "../_shared/refund.ts";
import { corsHeaders, serviceClient, stripe, userClient } from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const { data: auth } = await userClient(authHeader).auth.getUser();
    const player = auth.user;
    if (!player) return json({ error: "Not signed in." }, 401);

    const body = await req.json().catch(() => ({}));
    const matchId = body.match_id ?? body.matchId;
    const preview = body.preview === true;
    if (!matchId) return json({ error: "Missing match_id." }, 400);

    const admin = serviceClient();

    // The player's latest payment on this match — the amount + PI we refund against,
    // and (via refunded_at) the idempotency marker for retries after deletion.
    const { data: payment } = await admin
      .from("payments")
      .select("id, amount_cents, currency, status, stripe_payment_intent_id, refunded_at, refunded_cents")
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    // Identity comes from the verified JWT; we read via the service role so RLS
    // can't hide the row we're authorizing against.
    const { data: reservation } = await admin
      .from("reservations")
      .select("match_id, player_id, status, created_at")
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .maybeSingle();

    if (!reservation || reservation.status !== "confirmed") {
      // Retry replay: a prior call already refunded + removed the reservation.
      // Re-run the (idempotent) promotion and report success rather than 403.
      if (!preview && payment?.refunded_at) {
        await promoteWaitlist(admin, matchId);
        return json({ ok: true, alreadyProcessed: true, refundCents: payment.refunded_cents ?? 0 });
      }
      return json({ error: "You don't have a confirmed spot in this game." }, 403);
    }

    // Kickoff time drives the policy tiers.
    const { data: match, error: matchErr } = await admin
      .from("matches")
      .select("id, slot:slots(start_time)")
      .eq("id", matchId)
      .single();
    if (matchErr || !match) return json({ error: "Game not found." }, 404);
    // deno-lint-ignore no-explicit-any
    const startsAt = new Date((match as any).slot?.start_time);

    const amountCents = Number(payment?.amount_cents ?? 0);
    const currency = payment?.currency ?? "usd";
    const now = new Date();

    // SERVER-SIDE tier + amount. Grace uses the reservation's own createdAt.
    const { tier, percent } = computeRefund({
      now,
      joinedAt: new Date(reservation.created_at),
      startsAt,
    });
    const refundCents = calcRefundCents(amountCents, percent);
    const graceUntil = new Date(new Date(reservation.created_at).getTime() + 10 * 60 * 1000).toISOString();

    // Preview: compute only, change nothing. Powers the confirm dialog + undo.
    if (preview) {
      return json({ preview: true, tier, percent, refundCents, amountCents, currency, graceUntil });
    }

    // 1) Stripe refund — idempotency key derived from the payment row id, so a
    //    retry returns the same refund instead of charging back twice. (If a retry
    //    somehow crosses a tier boundary the amount would differ and Stripe would
    //    reject the reused key; the windows are minutes/hours so that's a non-issue
    //    within a retry burst.) Zero-refund tiers skip Stripe entirely.
    let refundId: string | null = null;
    if (refundCents > 0 && payment?.stripe_payment_intent_id) {
      const refund = await stripe.refunds.create(
        { payment_intent: payment.stripe_payment_intent_id, amount: refundCents },
        { idempotencyKey: `refund_${payment.id}` },
      );
      refundId = refund.id;
    }

    // 2) Ledger (idempotent — same values on replay).
    if (payment?.id) {
      await admin
        .from("payments")
        .update({
          refunded_cents: refundCents,
          refunded_at: new Date().toISOString(),
          stripe_refund_id: refundId,
        })
        .eq("id", payment.id);
    }

    // 3) Remove the reservation (idempotent — a second delete affects 0 rows).
    await admin.from("reservations").delete().eq("match_id", matchId).eq("player_id", player.id);

    // 4) Promote the waitlist (idempotent by the RPC's own design).
    await promoteWaitlist(admin, matchId);

    return json({ ok: true, tier, refundCents, amountCents, currency });
  } catch (e) {
    return json({ error: String(e?.message ?? e) }, 500);
  }
});

// deno-lint-ignore no-explicit-any
async function promoteWaitlist(admin: any, matchId: string): Promise<void> {
  // NOTE: param name assumed `match_id`; reconcile with the dashboard-defined
  // promote_waitlist(...) signature if it differs.
  const { error } = await admin.rpc("promote_waitlist", { match_id: matchId });
  if (error) throw error;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
