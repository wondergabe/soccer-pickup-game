// Shared payment operations for the cancel / enforce paths.
//
// refundAllConfirmed issues a 100% Stripe refund to every succeeded, not-yet-refunded
// payer on a match, recording per-payment status on the ledger. A refund that fails
// is written as refund_status='failed' with the error text — visible, never swallowed
// — and does NOT abort the others. Idempotent: reruns skip already-refunded rows and
// reuse a per-payment idempotency key so Stripe never double-refunds.

// deno-lint-ignore-file no-explicit-any
import Stripe from "https://esm.sh/stripe@16?target=deno";
import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

export interface RefundResult {
  paymentId: string;
  playerId: string;
  status: "refunded" | "failed";
  amountCents?: number;
  error?: string;
}

export interface RefundSummary {
  results: RefundResult[];
  refundedCount: number;
  failedCount: number;
}

export async function refundAllConfirmed(
  admin: SupabaseClient,
  stripe: Stripe,
  matchId: string,
): Promise<RefundSummary> {
  const { data: payments } = await admin
    .from("payments")
    .select("id, player_id, amount_cents, stripe_payment_intent_id, status, refund_status")
    .eq("match_id", matchId)
    .eq("status", "succeeded");

  const results: RefundResult[] = [];

  for (const p of payments ?? []) {
    // Already refunded on a prior run — skip (idempotent).
    if (p.refund_status === "refunded") {
      results.push({ paymentId: p.id, playerId: p.player_id, status: "refunded", amountCents: p.amount_cents });
      continue;
    }

    // Nothing to charge back (e.g. a $0 row) — record as refunded-0.
    if (!p.stripe_payment_intent_id || !(p.amount_cents > 0)) {
      await admin.from("payments").update({
        refund_status: "refunded",
        refunded_cents: 0,
        refunded_at: new Date().toISOString(),
      }).eq("id", p.id);
      results.push({ paymentId: p.id, playerId: p.player_id, status: "refunded", amountCents: 0 });
      continue;
    }

    try {
      const refund = await stripe.refunds.create(
        { payment_intent: p.stripe_payment_intent_id, amount: p.amount_cents },
        { idempotencyKey: `cancel_refund_${p.id}` },
      );
      await admin.from("payments").update({
        refund_status: "refunded",
        refunded_cents: p.amount_cents,
        refunded_at: new Date().toISOString(),
        stripe_refund_id: refund.id,
        refund_error: null,
      }).eq("id", p.id);
      results.push({ paymentId: p.id, playerId: p.player_id, status: "refunded", amountCents: p.amount_cents });
    } catch (e) {
      // Record the failure — surfaced to the caller, never swallowed. Continue so
      // one bad refund doesn't strand the rest.
      const message = String((e as any)?.message ?? e);
      await admin.from("payments").update({
        refund_status: "failed",
        refund_error: message,
        failed_at: new Date().toISOString(),
      }).eq("id", p.id);
      results.push({ paymentId: p.id, playerId: p.player_id, status: "failed", error: message });
    }
  }

  const failedCount = results.filter((r) => r.status === "failed").length;
  return { results, refundedCount: results.length - failedCount, failedCount };
}
