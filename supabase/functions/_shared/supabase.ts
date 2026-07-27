// Shared Supabase/Stripe clients + reservation helper for the payment functions.

import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2";
import Stripe from "https://esm.sh/stripe@16?target=deno";

export const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, {
  apiVersion: "2024-06-20",
  httpClient: Stripe.createFetchHttpClient(),
});

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

/** Service-role client — bypasses RLS. Use only for trusted, verified writes. */
export function serviceClient(): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
}

/** Client scoped to the caller's JWT, so reads respect RLS and auth.uid() works. */
export function userClient(authHeader: string): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    },
  );
}

/**
 * Idempotently record a successful payment and confirm its reserved paid hold.
 * Returns false when the hold expired or capacity is no longer available, so the
 * caller can automatically reverse the charge.
 */
export async function fulfillJoin(
  admin: SupabaseClient,
  opts: {
    matchId: string;
    playerId: string;
    paymentIntentId: string;
    amountCents: number;
    pricingSnapshotId?: string;
    pricingVersion?: number;
    position?: string;
    note?: string | null;
  },
): Promise<boolean> {
  const { data: payment, error: paymentError } = await admin
    .from("payments")
    .select(
      "id, match_id, player_id, amount_cents, pricing_snapshot_id, pricing_version, refunded_cents, refunded_at",
    )
    .eq("stripe_payment_intent_id", opts.paymentIntentId)
    .maybeSingle();
  if (paymentError) throw paymentError;
  if (!payment) throw new Error("Payment ledger entry not found.");
  if (
    payment.match_id !== opts.matchId || payment.player_id !== opts.playerId ||
    payment.amount_cents !== opts.amountCents ||
    (opts.pricingSnapshotId &&
      payment.pricing_snapshot_id !== opts.pricingSnapshotId) ||
    (opts.pricingVersion && payment.pricing_version !== opts.pricingVersion)
  ) {
    throw new Error(
      "Payment quote does not match the immutable ledger snapshot.",
    );
  }
  // Stripe can replay payment_intent.succeeded after a refund or after a player
  // intentionally leaves with no refund. Never recreate a released reservation.
  if (payment.refunded_at || Number(payment.refunded_cents ?? 0) > 0) {
    return false;
  }

  const { data: match, error: matchError } = await admin
    .from("matches")
    .select("price_per_player_cents, pricing_snapshot_id, pricing_version")
    .eq("id", opts.matchId)
    .maybeSingle();
  if (matchError) throw matchError;
  if (
    !match || match.price_per_player_cents !== payment.amount_cents ||
    match.pricing_snapshot_id !== payment.pricing_snapshot_id ||
    match.pricing_version !== payment.pricing_version
  ) {
    throw new Error(
      "Payment quote no longer matches the game pricing snapshot.",
    );
  }

  const { data: existing, error: existingError } = await admin
    .from("reservations")
    .select("status")
    .eq("match_id", opts.matchId)
    .eq("player_id", opts.playerId)
    .maybeSingle();
  if (existingError) throw existingError;

  // Compatibility for a PaymentIntent created immediately before this rollout:
  // acquire a hold now if the player has no reservation and capacity remains.
  if (!existing) {
    const { data: claimState, error: claimError } = await admin.rpc(
      "claim_paid_spot",
      {
        p_match_id: opts.matchId,
        p_player_id: opts.playerId,
        p_position: opts.position ?? "any",
        p_note: opts.note ?? null,
      },
    );
    if (claimError) throw claimError;
    if (claimState !== "pending_payment" && claimState !== "confirmed") {
      return false;
    }
  } else if (existing.status === "waitlist") {
    return false;
  }

  // Stripe has already been verified by the caller. Record that authoritative
  // success before the reservation transition so the database trigger can enforce
  // "no non-host confirmation without a succeeded payment."
  const { error: succeedError } = await admin
    .from("payments")
    .update({ status: "succeeded" })
    .eq("id", payment.id);
  if (succeedError) throw succeedError;

  const { data: confirmed, error: confirmError } = await admin.rpc(
    "confirm_paid_spot",
    {
      p_match_id: opts.matchId,
      p_player_id: opts.playerId,
    },
  );
  if (confirmError) throw confirmError;
  if (confirmed !== true) return false;
  return true;
}
