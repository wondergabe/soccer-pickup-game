// leave-paid-match
//
// Lets a player leave a paid game they've confirmed, refunding per a SERVER-SIDE
// refund tier (never a client-supplied amount). Issues the Stripe refund against
// the original PaymentIntent, records it on the ledger, and removes the
// reservation. Every step is idempotent, so the whole thing is safe to retry —
// including after a crash between steps.
//
// Request:  POST { match_id, preview? }   (Authorization: Bearer <jwt>)
// Preview:  { preview: true, tier, percent, refundCents, amountCents, currency, graceUntil }
// Execute:  { ok: true, tier, refundCents, amountCents, currency }

import {
  computeRefund,
  refundCents as calcRefundCents,
} from "../_shared/refund.ts";
import {
  corsHeaders,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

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
    const { data: payment, error: paymentError } = await admin
      .from("payments")
      .select(
        "id, amount_cents, currency, status, stripe_payment_intent_id, refunded_at, refunded_cents, refund_status",
      )
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .eq("status", "succeeded")
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (paymentError) throw paymentError;

    // Identity comes from the verified JWT; we read via the service role so RLS
    // can't hide the row we're authorizing against.
    const { data: reservation, error: reservationError } = await admin
      .from("reservations")
      .select("match_id, player_id, status, created_at")
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .maybeSingle();
    if (reservationError) throw reservationError;

    if (!reservation || reservation.status !== "confirmed") {
      // Retry replay: a prior call already refunded + removed the reservation.
      if (!preview && payment?.refunded_at) {
        return json({
          ok: true,
          alreadyProcessed: true,
          refundCents: payment.refunded_cents ?? 0,
        });
      }
      return json(
        { error: "You don't have a confirmed spot in this game." },
        403,
      );
    }

    if (!payment) {
      return json({
        error:
          "No successful payment was found for this paid reservation. Your spot was not changed.",
      }, 409);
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
    if (Number.isNaN(startsAt.getTime())) {
      return json({
        error:
          "This game has an invalid kickoff time. Your spot was not changed.",
      }, 409);
    }

    const amountCents = Number(payment.amount_cents);
    const currency = payment.currency ?? "usd";
    if (!(amountCents > 0) || !payment.stripe_payment_intent_id) {
      return json({
        error: "The payment record is incomplete. Your spot was not changed.",
      }, 409);
    }

    // Recovery after Stripe + ledger succeeded but the reservation delete did
    // not: finish the local cleanup without issuing another refund.
    if (
      !preview && payment.refund_status === "refunded" && payment.refunded_at
    ) {
      const { error: recoveryDeleteError } = await admin.from("reservations")
        .delete()
        .eq("match_id", matchId)
        .eq("player_id", player.id);
      if (recoveryDeleteError) throw recoveryDeleteError;
      return json({
        ok: true,
        alreadyProcessed: true,
        refundCents: payment.refunded_cents ?? 0,
        amountCents,
        currency,
      });
    }
    const now = new Date();

    // SERVER-SIDE tier + amount. Grace uses the reservation's own createdAt.
    const { tier, percent } = computeRefund({
      now,
      joinedAt: new Date(reservation.created_at),
      startsAt,
    });
    const refundCents = calcRefundCents(amountCents, percent);
    const graceUntil = new Date(
      new Date(reservation.created_at).getTime() + 10 * 60 * 1000,
    ).toISOString();

    // Preview: compute only, change nothing. Powers the confirm dialog + undo.
    if (preview) {
      return json({
        preview: true,
        tier,
        percent,
        refundCents,
        amountCents,
        currency,
        graceUntil,
      });
    }

    // 1) Stripe refund — the amount is durably claimed first and the idempotency
    //    key is derived from the payment row, so retries cannot double-refund or
    //    change amounts after crossing a policy boundary.
    const unfinishedRefundCents = (payment.refund_status === "processing" ||
        payment.refund_status === "failed") &&
        Number(payment.refunded_cents ?? 0) > 0
      ? Math.min(amountCents, Number(payment.refunded_cents))
      : null;
    let canonicalRefundCents = unfinishedRefundCents ?? refundCents;
    let refundId: string | null = null;

    if (canonicalRefundCents > 0) {
      // Atomically claim the refund amount before calling Stripe. Concurrent
      // requests and later retries then reuse the first amount + idempotency key,
      // even if a policy boundary passes between attempts.
      const { data: claim, error: claimError } = await admin
        .from("payments")
        .update({
          refund_status: "processing",
          refunded_cents: canonicalRefundCents,
          refund_error: null,
        })
        .eq("id", payment.id)
        .is("refund_status", null)
        .select("refunded_cents, refund_status")
        .maybeSingle();
      if (claimError) throw claimError;

      if (claim) {
        canonicalRefundCents = Number(claim.refunded_cents);
      } else {
        const { data: claimed, error: claimedError } = await admin
          .from("payments")
          .select("refunded_cents, refund_status, stripe_refund_id")
          .eq("id", payment.id)
          .single();
        if (claimedError) throw claimedError;
        canonicalRefundCents = Number(
          claimed.refunded_cents ?? canonicalRefundCents,
        );
        refundId = claimed.stripe_refund_id ?? null;

        if (claimed.refund_status === "failed") {
          const { error: retryClaimError } = await admin.from("payments")
            .update({ refund_status: "processing", refund_error: null })
            .eq("id", payment.id)
            .eq("refund_status", "failed");
          if (retryClaimError) throw retryClaimError;
        }
      }

      if (payment.refund_status !== "refunded" && !refundId) {
        try {
          const refund = await stripe.refunds.create(
            {
              payment_intent: payment.stripe_payment_intent_id,
              amount: canonicalRefundCents,
            },
            { idempotencyKey: `player_refund_${payment.id}` },
          );
          refundId = refund.id;
        } catch (e) {
          const message = String((e as { message?: string })?.message ?? e);
          await admin.from("payments").update({
            refund_status: "failed",
            refund_error: message,
            failed_at: new Date().toISOString(),
          }).eq("id", payment.id);
          return json({
            error:
              "The refund could not be completed. Your spot is still reserved; please try again.",
          }, 502);
        }
      }
    }

    // 2) Record completion before releasing the spot. A zero-refund leave still
    // gets a processed timestamp, but is not mislabeled as a monetary refund.
    const ledgerUpdate = canonicalRefundCents > 0
      ? {
        refund_status: "refunded",
        refunded_cents: canonicalRefundCents,
        refunded_at: new Date().toISOString(),
        stripe_refund_id: refundId,
        refund_error: null,
      }
      : {
        refunded_cents: 0,
        refunded_at: new Date().toISOString(),
      };
    const { error: ledgerError } = await admin.from("payments").update(
      ledgerUpdate,
    ).eq("id", payment.id);
    if (ledgerError) throw ledgerError;

    // 3) Remove the reservation. The DB trigger offers the released seat to the
    // next waitlisted player as a time-limited pending-payment claim.
    const { error: deleteError } = await admin.from("reservations")
      .delete()
      .eq("match_id", matchId)
      .eq("player_id", player.id);
    if (deleteError) throw deleteError;

    return json({
      ok: true,
      tier,
      refundCents: canonicalRefundCents,
      amountCents,
      currency,
    });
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
