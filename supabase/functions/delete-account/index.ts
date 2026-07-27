// Immediate self-service account deletion.
//
// The caller's verified JWT is the only account identifier. Future hosted games
// are cancelled with full-refund processing, the player's remaining bookings
// are resolved under the published refund policy, personal/access data is
// removed or de-identified transactionally, and the Supabase Auth identity is
// soft-deleted so foreign-key-retained financial/safety records stay intact.

import {
  corsHeaders,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";
import {
  refundAllConfirmed,
  refundUnavailablePayment,
} from "../_shared/payments.ts";
import {
  computeRefund,
  refundCents as calculateRefundCents,
} from "../_shared/refund.ts";
import { avatarObjectPath, isFutureISO } from "../_shared/account-deletion.ts";

type EmbeddedSlot = { start_time?: string | null };
type EmbeddedMatch = {
  price_per_player?: number | null;
  slot?: EmbeddedSlot | EmbeddedSlot[] | null;
};
type ReservationRow = {
  match_id: string;
  status: string;
  payment_status?: string | null;
  created_at: string;
  match?: EmbeddedMatch | EmbeddedMatch[] | null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const { data: auth, error: authError } = await userClient(authHeader).auth
      .getUser();
    const user = auth.user;
    if (authError || !user) return json({ error: "Not signed in." }, 401);

    const admin = serviceClient();
    const now = new Date();
    let refundFailures = 0;

    // Keep the legacy avatar path before the profile is anonymized.
    const { data: profile, error: profileError } = await admin
      .from("profiles")
      .select("avatar_url")
      .eq("id", user.id)
      .maybeSingle();
    if (profileError) throw profileError;

    // A deleting host must not leave live games behind. Cancellation refunds
    // every payer first and records any Stripe failures for the existing retry
    // queue before the roster is removed.
    const { data: hostedMatches, error: hostedError } = await admin
      .from("matches")
      .select("id, status, slot:slots(start_time)")
      .eq("host_id", user.id)
      .neq("status", "cancelled");
    if (hostedError) throw hostedError;

    for (const hosted of hostedMatches ?? []) {
      const slot = one(
        (hosted as { slot?: EmbeddedSlot | EmbeddedSlot[] }).slot,
      );
      if (!isFutureISO(slot?.start_time, now)) continue;

      const summary = await refundAllConfirmed(admin, stripe, hosted.id);
      refundFailures += summary.failedCount;
      const { error: cancelError } = await admin.rpc("cancel_match_cleanup", {
        p_match_id: hosted.id,
        p_reason: "The host deleted their kickr account.",
      });
      if (cancelError) throw cancelError;
    }

    // Resolve the player's remaining future reservations. A Stripe failure is
    // recorded for reconciliation but never traps the user in an undeletable
    // account.
    const { data: reservationData, error: reservationsError } = await admin
      .from("reservations")
      .select(
        "match_id, status, payment_status, created_at, match:matches(price_per_player, slot:slots(start_time))",
      )
      .eq("player_id", user.id);
    if (reservationsError) throw reservationsError;

    for (const raw of reservationData ?? []) {
      const reservation = raw as ReservationRow;
      const match = one(reservation.match);
      const slot = one(match?.slot);
      if (!isFutureISO(slot?.start_time, now)) continue;

      if (
        reservation.status === "confirmed" &&
        Number(match?.price_per_player ?? 0) > 0
      ) {
        const failed = await resolveConfirmedPayment(
          admin,
          user.id,
          reservation,
          slot!.start_time!,
          now,
        );
        refundFailures += failed ? 1 : 0;
      } else if (reservation.status === "pending_payment") {
        const failed = await cancelPendingPayment(
          admin,
          user.id,
          reservation.match_id,
        );
        refundFailures += failed ? 1 : 0;
      }
    }

    // Delete every remaining reservation, including historical roster rows, then
    // remove/de-identify account data in one database transaction.
    const { error: reservationDeleteError } = await admin
      .from("reservations")
      .delete()
      .eq("player_id", user.id);
    if (reservationDeleteError) throw reservationDeleteError;

    const avatarPath = avatarObjectPath(profile?.avatar_url);
    if (avatarPath) {
      // A missing legacy object is already the desired end state.
      await admin.storage.from("avatars").remove([avatarPath]);
    }

    const { error: cleanupError } = await admin.rpc(
      "prepare_account_deletion",
      {
        p_user_id: user.id,
      },
    );
    if (cleanupError) throw cleanupError;

    // Soft deletion disables sign-in and scrubs Auth identity fields without
    // colliding with deliberately retained pseudonymous financial/safety rows.
    const { error: deleteError } = await admin.auth.admin.deleteUser(
      user.id,
      true,
    );
    if (deleteError) throw deleteError;

    return json({ ok: true, refundFailures });
  } catch (error) {
    return json(
      { error: String((error as { message?: string })?.message ?? error) },
      500,
    );
  }
});

async function resolveConfirmedPayment(
  // deno-lint-ignore no-explicit-any
  admin: any,
  userId: string,
  reservation: ReservationRow,
  startsAt: string,
  now: Date,
): Promise<boolean> {
  const { data: payment, error } = await admin
    .from("payments")
    .select(
      "id, amount_cents, currency, stripe_payment_intent_id, refunded_cents, refund_status",
    )
    .eq("match_id", reservation.match_id)
    .eq("player_id", userId)
    .eq("status", "succeeded")
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw error;
  if (!payment) return false;

  const amountCents = Number(payment.amount_cents);
  const alreadyRefunded = Math.max(0, Number(payment.refunded_cents ?? 0));
  const computation = computeRefund({
    now,
    joinedAt: new Date(reservation.created_at),
    startsAt: new Date(startsAt),
  });
  const policyRefund = calculateRefundCents(amountCents, computation.percent);
  const remainingRefund = Math.max(0, policyRefund - alreadyRefunded);

  if (remainingRefund === 0) {
    const { error: ledgerError } = await admin.from("payments").update({
      refunded_at: new Date().toISOString(),
    }).eq("id", payment.id);
    if (ledgerError) throw ledgerError;
    return false;
  }

  try {
    if (!payment.stripe_payment_intent_id) {
      throw new Error("Succeeded payment is missing its Stripe PaymentIntent.");
    }
    const refund = await stripe.refunds.create(
      {
        payment_intent: payment.stripe_payment_intent_id,
        amount: remainingRefund,
      },
      { idempotencyKey: `account_delete_refund_${payment.id}_${policyRefund}` },
    );
    const { error: ledgerError } = await admin.from("payments").update({
      refund_status: "refunded",
      refunded_cents: policyRefund,
      refunded_at: new Date().toISOString(),
      stripe_refund_id: refund.id,
      refund_error: null,
    }).eq("id", payment.id);
    if (ledgerError) throw ledgerError;
    return false;
  } catch (refundError) {
    const message = String(
      (refundError as { message?: string })?.message ?? refundError,
    );
    const { error: ledgerError } = await admin.from("payments").update({
      refund_status: "failed",
      refunded_at: new Date().toISOString(),
      refund_error: message,
      failed_at: new Date().toISOString(),
    }).eq("id", payment.id);
    if (ledgerError) throw ledgerError;

    await recordRefundFailure(admin, {
      paymentId: payment.id,
      paymentIntentId: payment.stripe_payment_intent_id,
      matchId: reservation.match_id,
      playerId: userId,
      expectedRefundCents: policyRefund,
      detail:
        `Account deletion completed, but the automatic refund failed: ${message}`,
    });
    return true;
  }
}

async function cancelPendingPayment(
  // deno-lint-ignore no-explicit-any
  admin: any,
  userId: string,
  matchId: string,
): Promise<boolean> {
  const { data: payment, error } = await admin
    .from("payments")
    .select("id, stripe_payment_intent_id, amount_cents, status")
    .eq("match_id", matchId)
    .eq("player_id", userId)
    .eq("status", "pending")
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw error;
  if (!payment?.stripe_payment_intent_id) return false;

  try {
    const intent = await stripe.paymentIntents.retrieve(
      payment.stripe_payment_intent_id,
    );
    if (intent.status === "succeeded") {
      await refundUnavailablePayment(
        admin,
        stripe,
        payment.stripe_payment_intent_id,
      );
    } else if (intent.status !== "canceled") {
      await stripe.paymentIntents.cancel(
        payment.stripe_payment_intent_id,
        {},
        { idempotencyKey: `account_delete_cancel_${payment.id}` },
      );
      const { error: ledgerError } = await admin.from("payments").update({
        status: "failed",
        failed_at: new Date().toISOString(),
        refund_error: "Account deleted before payment confirmation.",
      }).eq("id", payment.id);
      if (ledgerError) throw ledgerError;
    }
    return false;
  } catch (paymentError) {
    const message = String(
      (paymentError as { message?: string })?.message ?? paymentError,
    );
    const { error: ledgerError } = await admin.from("payments").update({
      status: "failed",
      failed_at: new Date().toISOString(),
      refunded_at: new Date().toISOString(),
      refund_status: "failed",
      refund_error: message,
    }).eq("id", payment.id);
    if (ledgerError) throw ledgerError;
    await recordRefundFailure(admin, {
      paymentId: payment.id,
      paymentIntentId: payment.stripe_payment_intent_id,
      matchId,
      playerId: userId,
      expectedRefundCents: Number(payment.amount_cents ?? 0),
      detail:
        `Account deletion completed, but the pending payment could not be cancelled or refunded: ${message}`,
    });
    return true;
  }
}

async function recordRefundFailure(
  // deno-lint-ignore no-explicit-any
  admin: any,
  finding: {
    paymentId: string;
    paymentIntentId: string | null;
    matchId: string;
    playerId: string;
    expectedRefundCents: number;
    detail: string;
  },
): Promise<void> {
  const today = new Date().toISOString().slice(0, 10);
  // The payment row already carries the durable failed status and error. A
  // reconciliation-log outage must not turn that refund failure into a barrier
  // that prevents the user from deleting their account.
  await admin.from("reconciliation_log").upsert({
    dedupe_key: `account_delete_refund:${finding.paymentId}`,
    run_date: today,
    kind: "refund_mismatch",
    severity: "error",
    payment_intent_id: finding.paymentIntentId,
    ledger_payment_id: finding.paymentId,
    match_id: finding.matchId,
    player_id: finding.playerId,
    stripe_amount_cents: finding.expectedRefundCents,
    ledger_amount_cents: 0,
    detail: finding.detail,
    resolved: false,
    last_seen_at: new Date().toISOString(),
  }, { onConflict: "dedupe_key" });
}

function one<T>(value: T | T[] | null | undefined): T | null {
  if (Array.isArray(value)) return value[0] ?? null;
  return value ?? null;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
