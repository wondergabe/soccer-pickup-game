// create-join-payment
//
// Creates a Stripe PaymentIntent for the per-head join fee of a paid game and
// records a `pending` payment row. The server reads the immutable retail pricing
// snapshot and only uses the client's expected quote to reject stale checkout.
//
// Request: POST { matchId, expectedPriceCents, expectedPricingSnapshotId,
//                 expectedPricingVersion, position?, note? }
// Response: { clientSecret, amountCents, pricingSnapshotId, pricingVersion }

import {
  corsHeaders,
  fulfillJoin,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";
import { refundUnavailablePayment } from "../_shared/payments.ts";
import { pricingQuoteMatches } from "../_shared/pricing.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const user = userClient(authHeader);
    const { data: auth } = await user.auth.getUser();
    const player = auth.user;
    if (!player) return json({ error: "Not signed in." }, 401);

    const {
      matchId,
      expectedPriceCents,
      expectedPricingSnapshotId,
      expectedPricingVersion,
      position,
      note,
    } = await req.json();
    if (!matchId) return json({ error: "Missing matchId." }, 400);
    if (
      !Number.isSafeInteger(expectedPriceCents) || expectedPriceCents <= 0 ||
      !Number.isSafeInteger(expectedPricingVersion) ||
      expectedPricingVersion <= 0 ||
      typeof expectedPricingSnapshotId !== "string"
    ) {
      return json({ error: "Missing or invalid expected pricing quote." }, 400);
    }
    // Read the match + slot the caller is allowed to see (RLS-scoped).
    const { data: match, error } = await user
      .from("matches")
      .select(
        "id, status, price_per_player_cents, pricing_snapshot_id, pricing_version, slot:slots(start_time)",
      )
      .eq("id", matchId)
      .single();
    if (error || !match) return json({ error: "Game not found." }, 404);

    const admin = serviceClient();
    const amountCents = Number(match.price_per_player_cents);
    const pricingSnapshotId = String(match.pricing_snapshot_id ?? "");
    const pricingVersion = Number(match.pricing_version);
    // deno-lint-ignore no-explicit-any
    const startTime = new Date((match as any).slot?.start_time ?? 0);
    if (
      !Number.isSafeInteger(amountCents) || amountCents <= 0 ||
      !pricingSnapshotId || !Number.isSafeInteger(pricingVersion)
    ) {
      return json({
        error: "Game pricing is unavailable.",
        errorCode: "PRICING_UNAVAILABLE",
      }, 409);
    }
    if (startTime.getTime() <= Date.now() || match.status === "cancelled") {
      return json({ error: "This game is no longer available." }, 409);
    }
    if (
      !pricingQuoteMatches(
        {
          amountCents: expectedPriceCents,
          snapshotId: expectedPricingSnapshotId,
          version: expectedPricingVersion,
        },
        { amountCents, snapshotId: pricingSnapshotId, version: pricingVersion },
      )
    ) {
      console.info(JSON.stringify({
        event: "pricing_quote_stale",
        matchId,
        playerId: player.id,
        expectedPriceCents,
        currentPriceCents: amountCents,
        expectedPricingVersion,
        currentPricingVersion: pricingVersion,
      }));
      return json({
        error: "The price changed. Refresh and confirm the current total.",
        errorCode: "PRICE_CHANGED",
        currentPriceCents: amountCents,
        pricingSnapshotId,
        pricingVersion,
      }, 409);
    }
    const { data: snapshot, error: snapshotError } = await admin
      .from("match_pricing_snapshots")
      .select(
        "id, version, retail_price_cents, guardrail_passed, legacy_backfill",
      )
      .eq("id", pricingSnapshotId)
      .eq("match_id", matchId)
      .maybeSingle();
    if (snapshotError) throw snapshotError;
    if (
      !snapshot || snapshot.version !== pricingVersion ||
      snapshot.retail_price_cents !== amountCents ||
      (!snapshot.guardrail_passed && !snapshot.legacy_backfill)
    ) {
      return json({
        error: "Game pricing is unavailable.",
        errorCode: "PRICING_UNAVAILABLE",
      }, 409);
    }

    const { data: existing, error: existingError } = await admin
      .from("reservations")
      .select("status, payment_deadline")
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .maybeSingle();
    if (existingError) throw existingError;

    if (existing?.status === "confirmed") {
      return json({ error: "You're already in this game." }, 409);
    }
    if (existing?.status === "waitlist") {
      return json({ error: "Your waitlist offer isn't ready yet." }, 409);
    }

    const { data: claimState, error: claimError } = await admin.rpc(
      "claim_paid_spot",
      {
        p_match_id: matchId,
        p_player_id: player.id,
        p_position: position ?? "any",
        p_note: note ?? null,
      },
    );
    if (claimError) throw claimError;
    if (claimState !== "pending_payment") {
      return json({ error: "This paid spot is no longer available." }, 409);
    }

    // Supabase owns the attempt identity. Concurrent requests and relaunches get
    // the same pending row and therefore the same Stripe idempotency key.
    let { data: attempt, error: attemptError } = await admin.rpc(
      "begin_join_payment_attempt",
      {
        p_match_id: matchId,
        p_player_id: player.id,
        p_amount_cents: amountCents,
        p_pricing_snapshot_id: pricingSnapshotId,
        p_pricing_version: pricingVersion,
      },
    );
    if (attemptError) throw attemptError;

    if (attempt?.stripe_payment_intent_id) {
      const existingIntent = await stripe.paymentIntents.retrieve(
        attempt.stripe_payment_intent_id,
      );
      if (existingIntent.status === "succeeded") {
        const confirmed = await fulfillJoin(admin, {
          matchId,
          playerId: player.id,
          paymentIntentId: existingIntent.id,
          amountCents: existingIntent.amount,
          pricingSnapshotId,
          pricingVersion,
          position: existingIntent.metadata?.position || position || "any",
          note: existingIntent.metadata?.note || note || null,
        });
        if (!confirmed) {
          await refundUnavailablePayment(admin, stripe, existingIntent.id);
          return json({
            error:
              "Your prior claim expired. Its completed charge has been automatically refunded.",
          }, 409);
        }
        return json({
          confirmed: true,
          paymentIntentId: existingIntent.id,
          amountCents,
          pricingSnapshotId,
          pricingVersion,
          reused: true,
        });
      }
      if (existingIntent.status !== "canceled") {
        return json({
          clientSecret: existingIntent.client_secret,
          paymentIntentId: existingIntent.id,
          amountCents,
          pricingSnapshotId,
          pricingVersion,
          reused: true,
        });
      }
      const { error: closeError } = await admin.from("payments")
        .update({ status: "failed" })
        .eq("id", attempt.id);
      if (closeError) throw closeError;
      const restarted = await admin.rpc("begin_join_payment_attempt", {
        p_match_id: matchId,
        p_player_id: player.id,
        p_amount_cents: amountCents,
        p_pricing_snapshot_id: pricingSnapshotId,
        p_pricing_version: pricingVersion,
      });
      if (restarted.error) throw restarted.error;
      attempt = restarted.data;
    }
    if (!attempt?.id) throw new Error("Could not create a payment attempt.");

    const intent = await stripe.paymentIntents.create({
      amount: amountCents,
      currency: "usd",
      automatic_payment_methods: { enabled: true },
      metadata: {
        match_id: matchId,
        player_id: player.id,
        position: position ?? "any",
        note: note ?? "",
        paid_spot_claim: "true",
        pricing_snapshot_id: pricingSnapshotId,
        pricing_version: String(pricingVersion),
        quoted_amount_cents: String(amountCents),
      },
    }, {
      idempotencyKey: `join_attempt_${attempt.id}`,
    });

    const { error: ledgerError } = await admin.from("payments").update({
      stripe_payment_intent_id: intent.id,
    }).eq("id", attempt.id);
    if (ledgerError) throw ledgerError;

    await admin.from("pricing_events").insert({
      event_name: "join_started",
      match_id: matchId,
      actor_id: player.id,
      dimensions: {
        retail_price_cents: amountCents,
        pricing_version: pricingVersion,
      },
    });
    console.info(JSON.stringify({
      event: "join_started",
      matchId,
      playerId: player.id,
      amountCents,
      pricingSnapshotId,
      pricingVersion,
    }));

    return json({
      clientSecret: intent.client_secret,
      paymentIntentId: intent.id,
      amountCents,
      pricingSnapshotId,
      pricingVersion,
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
