// reconcile-payments
//
// Nightly Stripe ↔ Supabase revenue assurance. New Stripe charges are checked
// against the ledger, while a rolling ledger lookback catches later refunds and
// status drift. Missing confirmed reservations are self-healed only when the
// payment has not been intentionally released by the leave/refund flow.
//
// Deploy without JWT verification. Authentication is the Vault-backed
// x-cron-secret shared with the scheduler.

// deno-lint-ignore-file no-explicit-any
import { fulfillJoin, serviceClient, stripe } from "../_shared/supabase.ts";
import {
  amountsDiffer,
  findingDedupeKey,
  isMissingStripeResource,
  reconciliationWindow,
} from "../_shared/reconciliation.ts";

interface Counts {
  recovered: number;
  stripe_without_ledger: number;
  missing_reservation: number;
  ledger_missing_intent: number;
  ledger_without_stripe: number;
  status_mismatch: number;
  amount_mismatch: number;
  refund_mismatch: number;
}

interface LedgerRow {
  id: string;
  match_id: string;
  player_id: string;
  stripe_payment_intent_id: string | null;
  amount_cents: number;
  refunded_cents: number | null;
  refunded_at: string | null;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const admin = serviceClient();
    const suppliedSecret = req.headers.get("x-cron-secret") ?? "";
    const { data: authorized, error: authError } = await admin.rpc(
      "verify_minimum_enforcer_secret",
      { p_secret: suppliedSecret },
    );
    if (authError) {
      return json({ error: "Authorization check failed." }, 500);
    }
    if (authorized !== true) return json({ error: "Forbidden." }, 403);

    const body = await req.json().catch(() => ({}));
    const window = reconciliationWindow(body?.date);
    const seenPI = new Set<string>();
    const counts: Counts = {
      recovered: 0,
      stripe_without_ledger: 0,
      missing_reservation: 0,
      ledger_missing_intent: 0,
      ledger_without_stripe: 0,
      status_mismatch: 0,
      amount_mismatch: 0,
      refund_mismatch: 0,
    };

    // Pass 1: every PaymentIntent created during the target UTC day.
    let startingAfter: string | undefined;
    for (;;) {
      const page = await stripe.paymentIntents.list({
        created: {
          gte: Math.floor(window.start.getTime() / 1_000),
          lt: Math.floor(window.end.getTime() / 1_000),
        },
        limit: 100,
        expand: ["data.latest_charge"],
        ...(startingAfter ? { starting_after: startingAfter } : {}),
      });

      for (const pi of page.data as any[]) {
        seenPI.add(pi.id);
        const ledger = await ledgerForIntent(admin, pi.id);
        await inspectIntent(admin, pi, ledger, window.runDate, counts);
      }

      if (!page.has_more) break;
      startingAfter = (page.data as any[]).at(-1)?.id;
      if (!startingAfter) break;
    }

    // Pass 2: recent successful ledger rows. This rolling lookback is deliberate:
    // a refund can happen weeks after the charge, so scanning only payment-created
    // yesterday would never catch that later Stripe ↔ ledger mismatch.
    const { data: rows, error: rowsError } = await admin
      .from("payments")
      .select(
        "id, match_id, player_id, stripe_payment_intent_id, amount_cents, refunded_cents, refunded_at",
      )
      .eq("status", "succeeded")
      .gte("created_at", window.lookbackStart.toISOString())
      .lt("created_at", window.end.toISOString());
    if (rowsError) throw rowsError;

    for (const ledger of (rows ?? []) as LedgerRow[]) {
      const paymentIntentId = ledger.stripe_payment_intent_id;
      if (!paymentIntentId) {
        counts.ledger_missing_intent++;
        await log(admin, {
          runDate: window.runDate,
          kind: "ledger_missing_intent",
          severity: "error",
          ledgerPaymentId: ledger.id,
          matchId: ledger.match_id,
          playerId: ledger.player_id,
          ledgerAmountCents: ledger.amount_cents,
          detail:
            "A succeeded ledger row has no Stripe PaymentIntent reference.",
        });
        continue;
      }
      if (seenPI.has(paymentIntentId)) continue;

      let pi: any;
      try {
        pi = await stripe.paymentIntents.retrieve(paymentIntentId, {
          expand: ["latest_charge"],
        }) as any;
      } catch (error) {
        // A timeout or Stripe rate limit must fail the run and be retried; it is
        // not evidence that the PaymentIntent does not exist.
        if (!isMissingStripeResource(error)) throw error;
        counts.ledger_without_stripe++;
        await log(admin, {
          runDate: window.runDate,
          kind: "ledger_without_stripe",
          severity: "error",
          paymentIntentId,
          ledgerPaymentId: ledger.id,
          matchId: ledger.match_id,
          playerId: ledger.player_id,
          ledgerAmountCents: ledger.amount_cents,
          detail: `Ledger says succeeded but Stripe retrieval failed: ${
            message(error)
          }`,
        });
        continue;
      }
      await inspectIntent(admin, pi, ledger, window.runDate, counts);
    }

    return json({
      runDate: window.runDate,
      lookbackStart: window.lookbackStart.toISOString(),
      counts,
    });
  } catch (error) {
    const detail = message(error);
    const status = detail.startsWith("date must") ? 400 : 500;
    return json({ error: detail }, status);
  }
});

async function inspectIntent(
  admin: any,
  pi: any,
  ledger: LedgerRow | null,
  runDate: string,
  counts: Counts,
): Promise<void> {
  const matchId: string | null = ledger?.match_id ?? pi.metadata?.match_id ??
    null;
  const playerId: string | null = ledger?.player_id ?? pi.metadata?.player_id ??
    null;
  const stripeRefunded = Number(
    pi.latest_charge && typeof pi.latest_charge === "object"
      ? pi.latest_charge.amount_refunded ?? 0
      : 0,
  );

  if (ledger && pi.status !== "succeeded") {
    counts.status_mismatch++;
    await log(admin, {
      runDate,
      kind: "status_mismatch",
      severity: "error",
      paymentIntentId: pi.id,
      ledgerPaymentId: ledger.id,
      matchId,
      playerId,
      stripeAmountCents: Number(pi.amount ?? 0),
      ledgerAmountCents: ledger.amount_cents,
      detail: `Ledger says succeeded but Stripe status is "${pi.status}".`,
    });
    return;
  }

  if (pi.status !== "succeeded") return;

  if (!ledger) {
    counts.stripe_without_ledger++;
    await log(admin, {
      runDate,
      kind: "stripe_without_ledger",
      severity: "error",
      paymentIntentId: pi.id,
      matchId,
      playerId,
      stripeAmountCents: Number(pi.amount ?? 0),
      detail: "Stripe succeeded, but there is no matching Supabase ledger row.",
    });
    return;
  }

  if (amountsDiffer(pi.amount, ledger.amount_cents)) {
    counts.amount_mismatch++;
    await log(admin, {
      runDate,
      kind: "amount_mismatch",
      severity: "error",
      paymentIntentId: pi.id,
      ledgerPaymentId: ledger.id,
      matchId,
      playerId,
      stripeAmountCents: Number(pi.amount ?? 0),
      ledgerAmountCents: ledger.amount_cents,
      detail: "Charged amount differs between Stripe and the Supabase ledger.",
    });
  }

  if (amountsDiffer(stripeRefunded, ledger.refunded_cents)) {
    counts.refund_mismatch++;
    await log(admin, {
      runDate,
      kind: "refund_mismatch",
      severity: "error",
      paymentIntentId: pi.id,
      ledgerPaymentId: ledger.id,
      matchId,
      playerId,
      stripeAmountCents: stripeRefunded,
      ledgerAmountCents: Number(ledger.refunded_cents ?? 0),
      detail: "Refunded amount differs between Stripe and the Supabase ledger.",
    });
  }

  // `refunded_at` is also written for an intentional zero-refund leave. That
  // marker is critical: without it, reconciliation would wrongly re-seat someone
  // who legitimately cancelled inside the no-refund window.
  if (ledger.refunded_at || stripeRefunded > 0 || !matchId || !playerId) return;

  const { data: reservation, error: reservationError } = await admin
    .from("reservations")
    .select("status")
    .eq("match_id", matchId)
    .eq("player_id", playerId)
    .maybeSingle();
  if (reservationError) throw reservationError;
  if (reservation?.status === "confirmed") return;

  try {
    const recovered = await fulfillJoin(admin, {
      matchId,
      playerId,
      paymentIntentId: pi.id,
      amountCents: Number(pi.amount),
      pricingSnapshotId: pi.metadata?.pricing_snapshot_id || undefined,
      pricingVersion: Number(pi.metadata?.pricing_version) || undefined,
      position: pi.metadata?.position || "any",
      note: pi.metadata?.note || null,
    });
    if (!recovered) throw new Error("The paid spot is no longer available.");

    counts.recovered++;
    await log(admin, {
      runDate,
      kind: "recovered",
      severity: "info",
      paymentIntentId: pi.id,
      ledgerPaymentId: ledger.id,
      matchId,
      playerId,
      stripeAmountCents: Number(pi.amount ?? 0),
      ledgerAmountCents: ledger.amount_cents,
      detail:
        "Restored a missing confirmed reservation from a succeeded payment.",
      resolved: true,
    });
  } catch (error) {
    counts.missing_reservation++;
    await log(admin, {
      runDate,
      kind: "missing_reservation",
      severity: "error",
      paymentIntentId: pi.id,
      ledgerPaymentId: ledger.id,
      matchId,
      playerId,
      stripeAmountCents: Number(pi.amount ?? 0),
      ledgerAmountCents: ledger.amount_cents,
      detail:
        `Succeeded payment has no confirmed reservation; recovery failed: ${
          message(error)
        }`,
    });
  }
}

async function ledgerForIntent(
  admin: any,
  paymentIntentId: string,
): Promise<LedgerRow | null> {
  const { data, error } = await admin
    .from("payments")
    .select(
      "id, match_id, player_id, stripe_payment_intent_id, amount_cents, refunded_cents, refunded_at",
    )
    .eq("stripe_payment_intent_id", paymentIntentId)
    .maybeSingle();
  if (error) throw error;
  return data as LedgerRow | null;
}

interface Finding {
  runDate: string;
  kind: keyof Counts;
  severity: "info" | "warning" | "error";
  paymentIntentId?: string | null;
  ledgerPaymentId?: string | null;
  matchId?: string | null;
  playerId?: string | null;
  stripeAmountCents?: number | null;
  ledgerAmountCents?: number | null;
  detail: string;
  resolved?: boolean;
}

async function log(admin: any, finding: Finding): Promise<void> {
  const resolved = finding.resolved === true;
  const now = new Date().toISOString();
  const { error } = await admin.from("reconciliation_log").upsert({
    dedupe_key: findingDedupeKey(
      finding.kind,
      finding.paymentIntentId,
      finding.ledgerPaymentId,
    ),
    run_date: finding.runDate,
    kind: finding.kind,
    severity: finding.severity,
    payment_intent_id: finding.paymentIntentId ?? null,
    ledger_payment_id: finding.ledgerPaymentId ?? null,
    match_id: finding.matchId ?? null,
    player_id: finding.playerId ?? null,
    stripe_amount_cents: finding.stripeAmountCents ?? null,
    ledger_amount_cents: finding.ledgerAmountCents ?? null,
    detail: finding.detail,
    resolved,
    resolved_at: resolved ? now : null,
    resolved_by: null,
    resolution_note: resolved
      ? "Automatically recovered by reconciliation."
      : null,
    last_seen_at: now,
  }, { onConflict: "dedupe_key" });
  if (error) throw error;
}

function message(error: unknown): string {
  return String((error as { message?: string })?.message ?? error);
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
