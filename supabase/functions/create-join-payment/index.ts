// create-join-payment
//
// Creates a Stripe PaymentIntent for the per-head join fee of a paid game and
// records a `pending` payment row. The amount is computed server-side from the
// field fee — the client never sends money amounts.
//
// Request:  POST { matchId, position?, note? }   (Authorization: Bearer <jwt>)
// Response: { clientSecret, amountCents } | { free: true }

import { computeAmountCents } from "../_shared/pricing.ts";
import { corsHeaders, serviceClient, stripe, userClient } from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const user = userClient(authHeader);
    const { data: auth } = await user.auth.getUser();
    const player = auth.user;
    if (!player) return json({ error: "Not signed in." }, 401);

    const { matchId, position, note, attemptNonce } = await req.json();
    if (!matchId) return json({ error: "Missing matchId." }, 400);
    // The client sends a per-attempt nonce; combined with match+player it makes the
    // PaymentIntent creation idempotent, so a retried attempt reuses the same intent
    // instead of spawning duplicates (and duplicate pending ledger rows).
    const nonce = typeof attemptNonce === "string" && attemptNonce.length > 0
      ? attemptNonce
      : crypto.randomUUID();

    // Read the match + slot the caller is allowed to see (RLS-scoped).
    const { data: match, error } = await user
      .from("matches")
      .select("id, status, player_cap, slot:slots(base_price)")
      .eq("id", matchId)
      .single();
    if (error || !match) return json({ error: "Game not found." }, 404);
    if (match.status !== "open") return json({ error: "This game isn't open to join." }, 409);

    // deno-lint-ignore no-explicit-any
    const basePrice = Number((match as any).slot?.base_price ?? 0);
    const amountCents = computeAmountCents(basePrice, Number(match.player_cap));
    if (amountCents === 0) return json({ free: true });

    // Guard against double-joining.
    const { data: already } = await user
      .from("reservations")
      .select("match_id")
      .eq("match_id", matchId)
      .eq("player_id", player.id)
      .maybeSingle();
    if (already) return json({ error: "You're already in this game." }, 409);

    const intent = await stripe.paymentIntents.create({
      amount: amountCents,
      currency: "usd",
      automatic_payment_methods: { enabled: true },
      metadata: { match_id: matchId, player_id: player.id, position: position ?? "any", note: note ?? "" },
    }, {
      idempotencyKey: `join_${matchId}_${player.id}_${nonce}`,
    });

    // Ledger row (service role — clients can't write payments).
    const admin = serviceClient();
    await admin.from("payments").insert({
      match_id: matchId,
      player_id: player.id,
      amount_cents: amountCents,
      currency: "usd",
      status: "pending",
      stripe_payment_intent_id: intent.id,
    });

    return json({ clientSecret: intent.client_secret, paymentIntentId: intent.id, amountCents });
  } catch (e) {
    return json({ error: String(e?.message ?? e) }, 500);
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
