// confirm-join
//
// The instant-UX path: after PaymentSheet reports success, the app calls this to
// have the server re-verify the PaymentIntent with Stripe and insert the
// reservation. Idempotent with the webhook backstop.
//
// Request:  POST { paymentIntentId }   (Authorization: Bearer <jwt>)
// Response: { ok: true }

import {
  corsHeaders,
  fulfillJoin,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";
import { refundUnavailablePayment } from "../_shared/payments.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const { data: auth } = await userClient(authHeader).auth.getUser();
    const player = auth.user;
    if (!player) return json({ error: "Not signed in." }, 401);

    const { paymentIntentId } = await req.json();
    if (!paymentIntentId) {
      return json({ error: "Missing paymentIntentId." }, 400);
    }

    const intent = await stripe.paymentIntents.retrieve(paymentIntentId);
    if (intent.status !== "succeeded") {
      return json({ error: "Payment not completed." }, 402);
    }

    // The PI must belong to this user — never trust the client's identity claim.
    if (intent.metadata?.player_id !== player.id) {
      return json({ error: "Payment mismatch." }, 403);
    }

    const admin = serviceClient();
    const confirmed = await fulfillJoin(admin, {
      matchId: intent.metadata.match_id,
      playerId: player.id,
      paymentIntentId: intent.id,
      amountCents: intent.amount,
      pricingSnapshotId: intent.metadata.pricing_snapshot_id,
      pricingVersion: Number(intent.metadata.pricing_version) || undefined,
      position: intent.metadata.position || "any",
      note: intent.metadata.note || null,
    });
    if (!confirmed) {
      await refundUnavailablePayment(admin, stripe, intent.id);
      return json({
        error:
          "Your claim expired before payment completed. The charge was automatically refunded.",
      }, 409);
    }

    return json({ ok: true });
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
