// Shared Supabase/Stripe clients + reservation helper for the payment functions.

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import Stripe from "https://esm.sh/stripe@16?target=deno";

export const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, {
  apiVersion: "2024-06-20",
  httpClient: Stripe.createFetchHttpClient(),
});

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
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
    { global: { headers: { Authorization: authHeader } }, auth: { persistSession: false } },
  );
}

/**
 * Idempotently record a successful payment and insert the reservation.
 * Safe to call from both confirm-join and the webhook — the second caller is a
 * no-op. Relies on the DB trigger to assign confirmed/waitlist status.
 */
export async function fulfillJoin(
  admin: SupabaseClient,
  opts: { matchId: string; playerId: string; paymentIntentId: string; position?: string; note?: string | null },
): Promise<void> {
  // Mark the payment succeeded (no-op if already).
  await admin
    .from("payments")
    .update({ status: "succeeded" })
    .eq("stripe_payment_intent_id", opts.paymentIntentId);

  // Only insert if the player isn't already on the roster.
  const { data: existing } = await admin
    .from("reservations")
    .select("match_id")
    .eq("match_id", opts.matchId)
    .eq("player_id", opts.playerId)
    .maybeSingle();

  if (existing) return;

  const { error } = await admin.from("reservations").insert({
    match_id: opts.matchId,
    player_id: opts.playerId,
    position: opts.position ?? "any",
    note: opts.note ?? null,
  });
  if (error) throw error;
}
