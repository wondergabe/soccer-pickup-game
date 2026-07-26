// stripe-webhook
//
// Source-of-truth backstop for the payment lifecycle. Verifies the Stripe signature,
// then handles a small set of events idempotently. Safe to receive duplicates.
//
// Handled events:
//   • payment_intent.succeeded        → fulfill the join (mark paid + insert
//                                        reservation, idempotent)
//   • payment_intent.payment_failed   → mark the ledger row failed + release any
//                                        pending_payment claim, then re-promote
//   • charge.refunded                  → sync the ledger to Stripe's refund
//   • charge.dispute.created           → flag the ledger disputed (NEVER auto-remove
//                                        the player)
//
// Deploy WITHOUT JWT verification:  supabase functions deploy stripe-webhook --no-verify-jwt
// Then add the endpoint + signing secret (STRIPE_WEBHOOK_SECRET) in the Stripe dashboard.

// deno-lint-ignore-file no-explicit-any
import { fulfillJoin, serviceClient, stripe } from "../_shared/supabase.ts";
import { refundUnavailablePayment } from "../_shared/payments.ts";

Deno.serve(async (req) => {
  // 1. Verify signature — reject anything unsigned or tampered.
  const signature = req.headers.get("stripe-signature");
  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET");
  if (!signature || !secret) {
    return new Response("Missing signature.", { status: 400 });
  }

  let event: any;
  try {
    const body = await req.text();
    // Async variant is required on Deno (Web Crypto).
    event = await stripe.webhooks.constructEventAsync(body, signature, secret);
  } catch (e) {
    return new Response(`Bad signature: ${String((e as any)?.message ?? e)}`, {
      status: 400,
    });
  }

  const admin = serviceClient();

  try {
    switch (event.type) {
      case "payment_intent.succeeded": {
        const intent = event.data.object;
        const meta = intent.metadata ?? {};
        if (meta.match_id && meta.player_id) {
          // fulfillJoin is idempotent: marks the payment succeeded and inserts the
          // reservation only if it isn't already on the roster.
          const confirmed = await fulfillJoin(admin, {
            matchId: meta.match_id,
            playerId: meta.player_id,
            paymentIntentId: intent.id,
            amountCents: intent.amount,
            pricingSnapshotId: meta.pricing_snapshot_id,
            pricingVersion: Number(meta.pricing_version) || undefined,
            position: meta.position || "any",
            note: meta.note || null,
          });
          if (!confirmed) {
            await refundUnavailablePayment(admin, stripe, intent.id);
          } else {
            // Capture Stripe's actual processing fee when the balance transaction
            // is available; finance falls back to the modeled fee until then.
            const detailed = await stripe.paymentIntents.retrieve(intent.id, {
              expand: ["latest_charge.balance_transaction"],
            });
            const charge = typeof detailed.latest_charge === "object"
              ? detailed.latest_charge
              : null;
            const balance =
              charge && typeof charge.balance_transaction === "object"
                ? charge.balance_transaction
                : null;
            if (balance?.fee != null) {
              await admin.from("payments")
                .update({ processing_fee_cents: balance.fee })
                .eq("stripe_payment_intent_id", intent.id);
            }
          }
        }
        break;
      }

      case "payment_intent.payment_failed": {
        const intent = event.data.object;
        const meta = intent.metadata ?? {};
        // Mark the ledger row failed (idempotent — fixed values).
        await admin.from("payments")
          .update({ status: "failed", failed_at: new Date().toISOString() })
          .eq("stripe_payment_intent_id", intent.id);
        if (meta.match_id) {
          await admin.from("pricing_events").insert({
            event_name: "payment_failed",
            match_id: meta.match_id,
            actor_id: meta.player_id ?? null,
            dimensions: {
              retail_price_cents: intent.amount ?? null,
              pricing_version: Number(meta.pricing_version) || null,
            },
          });
        }

        // Release a promoted-but-unpaid claim so the spot can go to the next player.
        if (meta.match_id && meta.player_id) {
          await admin.from("reservations")
            .delete()
            .eq("match_id", meta.match_id)
            .eq("player_id", meta.player_id)
            .eq("status", "pending_payment");
        }
        break;
      }

      case "charge.refunded": {
        // Backstop for refunds initiated anywhere (dashboard, cancel path). Sync the
        // ledger to Stripe's numbers. Idempotent — writes the same values on replay.
        const charge = event.data.object;
        const paymentIntentId = charge.payment_intent as string | null;
        if (paymentIntentId) {
          const latestRefund = charge.refunds?.data?.[0]?.id ?? null;
          const { data: payment } = await admin.from("payments")
            .update({
              refund_status: "refunded",
              refunded_cents: charge.amount_refunded ?? 0,
              refunded_at: new Date().toISOString(),
              stripe_refund_id: latestRefund,
            })
            .eq("stripe_payment_intent_id", paymentIntentId)
            .select("match_id")
            .maybeSingle();
          if (payment?.match_id) {
            await admin.rpc("recompute_match_economics", {
              p_match_id: payment.match_id,
            });
          }
        }
        break;
      }

      case "charge.dispute.created": {
        // Flag the ledger; a dispute is a money matter, NOT grounds to remove the
        // player from the roster.
        const dispute = event.data.object;
        const paymentIntentId = dispute.payment_intent as string | null;
        if (paymentIntentId) {
          const { data: payment } = await admin.from("payments")
            .update({
              disputed_at: new Date().toISOString(),
              disputed_cents: dispute.amount ?? 0,
            })
            .eq("stripe_payment_intent_id", paymentIntentId)
            .select("match_id")
            .maybeSingle();
          if (payment?.match_id) {
            await admin.rpc("recompute_match_economics", {
              p_match_id: payment.match_id,
            });
          }
        }
        break;
      }

      default:
        // Unhandled event types are acknowledged so Stripe stops retrying.
        break;
    }
  } catch (e) {
    // Log + 500 so Stripe retries with backoff.
    console.error(`webhook ${event.type} failed`, e);
    return new Response("handler failed", { status: 500 });
  }

  return new Response(JSON.stringify({ received: true }), {
    headers: { "Content-Type": "application/json" },
  });
});
