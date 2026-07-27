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
import { remainingRefundCents, shouldSkipUnavailableRefund } from "./refund.ts";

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

/**
 * Reverse a successful PaymentIntent when its paid seat hold expired before
 * confirmation. Stripe idempotency makes confirm-join and webhook races safe.
 */
export async function refundUnavailablePayment(
  admin: SupabaseClient,
  stripe: Stripe,
  paymentIntentId: string,
): Promise<void> {
  const { data: payment, error: paymentError } = await admin
    .from("payments")
    .select("id, amount_cents, refunded_cents, refunded_at, refund_status")
    .eq("stripe_payment_intent_id", paymentIntentId)
    .maybeSingle();
  if (paymentError) throw paymentError;

  // `refunded_at` is also the terminal marker for an intentional zero-refund
  // leave. A delayed Stripe success webhook must not overturn that decision.
  if (
    payment &&
    shouldSkipUnavailableRefund(
      payment.amount_cents,
      payment.refunded_cents,
      payment.refunded_at,
    )
  ) {
    return;
  }

  const refund = await stripe.refunds.create(
    { payment_intent: paymentIntentId },
    { idempotencyKey: `unavailable_refund_${payment?.id ?? paymentIntentId}` },
  );

  if (payment) {
    const { error: ledgerError } = await admin.from("payments").update({
      status: "succeeded",
      refund_status: "refunded",
      refunded_cents: payment.amount_cents,
      refunded_at: new Date().toISOString(),
      stripe_refund_id: refund.id,
      refund_error: null,
    }).eq("id", payment.id);
    if (ledgerError) throw ledgerError;
  }
}

export async function refundAllConfirmed(
  admin: SupabaseClient,
  stripe: Stripe,
  matchId: string,
): Promise<RefundSummary> {
  const { data: payments, error: paymentsError } = await admin
    .from("payments")
    .select(
      "id, player_id, amount_cents, stripe_payment_intent_id, status, refund_status, refunded_cents",
    )
    .eq("match_id", matchId)
    .eq("status", "succeeded");

  if (paymentsError) throw paymentsError;

  const results: RefundResult[] = [];

  for (const p of payments ?? []) {
    const remainingCents = remainingRefundCents(
      p.amount_cents,
      p.refunded_cents,
    );

    // Already fully refunded on a prior run — skip (idempotent).
    if (remainingCents === 0) {
      results.push({
        paymentId: p.id,
        playerId: p.player_id,
        status: "refunded",
        amountCents: p.amount_cents,
      });
      continue;
    }

    // A succeeded paid ledger entry without its Stripe reference is corrupted.
    // Never label it refunded: keep it visible for retry/manual intervention.
    if (!p.stripe_payment_intent_id) {
      const message = "Succeeded payment is missing its Stripe PaymentIntent.";
      const { error: ledgerError } = await admin.from("payments").update({
        refund_status: "failed",
        refund_error: message,
        failed_at: new Date().toISOString(),
      }).eq("id", p.id);
      results.push({
        paymentId: p.id,
        playerId: p.player_id,
        status: "failed",
        error: ledgerError
          ? `${message} Ledger update failed: ${ledgerError.message}`
          : message,
      });
      continue;
    }

    try {
      const refund = await stripe.refunds.create(
        { payment_intent: p.stripe_payment_intent_id, amount: remainingCents },
        // The target total keeps retries stable when this is a top-up after a
        // prior partial refund.
        { idempotencyKey: `cancel_refund_${p.id}_${p.amount_cents}` },
      );
      const { error: ledgerError } = await admin.from("payments").update({
        refund_status: "refunded",
        refunded_cents: p.amount_cents,
        refunded_at: new Date().toISOString(),
        stripe_refund_id: refund.id,
        refund_error: null,
      }).eq("id", p.id);
      if (ledgerError) {
        throw new Error(
          `Stripe refunded successfully, but the ledger update failed: ${ledgerError.message}`,
        );
      }
      results.push({
        paymentId: p.id,
        playerId: p.player_id,
        status: "refunded",
        amountCents: p.amount_cents,
      });
    } catch (e) {
      // Record the failure — surfaced to the caller, never swallowed. Continue so
      // one bad refund doesn't strand the rest.
      const message = String((e as any)?.message ?? e);
      const { error: ledgerError } = await admin.from("payments").update({
        refund_status: "failed",
        refund_error: message,
        failed_at: new Date().toISOString(),
      }).eq("id", p.id);
      results.push({
        paymentId: p.id,
        playerId: p.player_id,
        status: "failed",
        error: ledgerError
          ? `${message} Ledger update failed: ${ledgerError.message}`
          : message,
      });
    }
  }

  const failedCount = results.filter((r) => r.status === "failed").length;
  return { results, refundedCount: results.length - failedCount, failedCount };
}
