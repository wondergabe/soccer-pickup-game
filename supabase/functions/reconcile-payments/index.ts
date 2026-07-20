// reconcile-payments
//
// Scheduled (pg_cron nightly). Pulls yesterday's PaymentIntents from Stripe and
// diffs them against our ledger, writing findings to reconciliation_log for an admin
// to review. Detects:
//   • recovered            — succeeded in Stripe but no confirmed reservation; runs
//                            the webhook backstop (fulfillJoin) to self-heal, logged.
//   • missing_reservation  — succeeded in Stripe, backstop couldn't recover / no ledger.
//   • refund_mismatch      — Stripe's refunded amount ≠ the ledger's.
//   • ledger_without_stripe— ledger says succeeded but Stripe has no such PaymentIntent.
//   • status_mismatch      — ledger says succeeded but Stripe disagrees.
//
// Idempotent: findings upsert on (run_date, payment_intent_id, kind); recovery via
// fulfillJoin is itself idempotent.
//
// Auth: shared secret header. Deploy WITHOUT JWT verification:
//   supabase functions deploy reconcile-payments --no-verify-jwt
// Set CRON_SECRET on the function (same value as the app.cron_secret GUC).

// deno-lint-ignore-file no-explicit-any
import { fulfillJoin, serviceClient, stripe } from "../_shared/supabase.ts";

Deno.serve(async (req) => {
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return new Response("Forbidden", { status: 403 });
  }

  const admin = serviceClient();

  // Reconcile "yesterday" in UTC. A `date` in the body overrides it (manual testing).
  const body = await req.json().catch(() => ({}));
  const anchor = typeof body?.date === "string" ? new Date(`${body.date}T00:00:00Z`) : new Date();
  const dayStart = new Date(Date.UTC(anchor.getUTCFullYear(), anchor.getUTCMonth(), anchor.getUTCDate()));
  const start = typeof body?.date === "string" ? dayStart : new Date(dayStart.getTime() - 24 * 3600 * 1000);
  const end = new Date(start.getTime() + 24 * 3600 * 1000);
  const runDate = start.toISOString().slice(0, 10);
  const gte = Math.floor(start.getTime() / 1000);
  const lt = Math.floor(end.getTime() / 1000);

  const seenPI = new Set<string>();
  const counts = { recovered: 0, missing_reservation: 0, refund_mismatch: 0, ledger_without_stripe: 0, status_mismatch: 0 };

  // ── Pass 1: Stripe → ledger ───────────────────────────────────────────────
  let startingAfter: string | undefined;
  for (;;) {
    const page = await stripe.paymentIntents.list({
      created: { gte, lt },
      limit: 100,
      expand: ["data.latest_charge"],
      ...(startingAfter ? { starting_after: startingAfter } : {}),
    });

    for (const pi of page.data as any[]) {
      seenPI.add(pi.id);
      if (pi.status !== "succeeded") continue; // only reconcile money that actually moved

      const meta = pi.metadata ?? {};
      const matchId: string | null = meta.match_id ?? null;
      const playerId: string | null = meta.player_id ?? null;

      const { data: ledger } = await admin
        .from("payments")
        .select("id, status, refunded_cents, amount_cents")
        .eq("stripe_payment_intent_id", pi.id)
        .maybeSingle();

      // Is the player actually on the roster as confirmed?
      let confirmed = false;
      if (matchId && playerId) {
        const { data: r } = await admin
          .from("reservations")
          .select("match_id")
          .eq("match_id", matchId)
          .eq("player_id", playerId)
          .eq("status", "confirmed")
          .maybeSingle();
        confirmed = !!r;
      }

      // (a) Succeeded in Stripe with no confirmed reservation → run the backstop.
      if (matchId && playerId && !confirmed) {
        try {
          await fulfillJoin(admin, {
            matchId, playerId, paymentIntentId: pi.id,
            position: meta.position || "any", note: meta.note || null,
          });
          counts.recovered++;
          await log(admin, {
            runDate, kind: "recovered", severity: "warning",
            paymentIntentId: pi.id, matchId, playerId, stripeAmountCents: pi.amount ?? null,
            detail: "Succeeded in Stripe with no confirmed reservation — ran backstop recovery.",
          });
        } catch (e) {
          counts.missing_reservation++;
          await log(admin, {
            runDate, kind: "missing_reservation", severity: "error",
            paymentIntentId: pi.id, matchId, playerId, stripeAmountCents: pi.amount ?? null,
            detail: `Succeeded in Stripe but recovery failed: ${msg(e)}`,
          });
        }
      } else if (!ledger) {
        // Succeeded PI with no ledger row and no usable metadata to recover from.
        counts.missing_reservation++;
        await log(admin, {
          runDate, kind: "missing_reservation", severity: "error",
          paymentIntentId: pi.id, matchId, playerId, stripeAmountCents: pi.amount ?? null,
          detail: "Succeeded in Stripe but there's no matching ledger row.",
        });
      }

      // (c) Refund mismatch: Stripe's refunded amount vs the ledger's.
      const charge = pi.latest_charge && typeof pi.latest_charge === "object" ? pi.latest_charge : null;
      const stripeRefunded = Number(charge?.amount_refunded ?? 0);
      const ledgerRefunded = Number(ledger?.refunded_cents ?? 0);
      if (ledger && stripeRefunded !== ledgerRefunded) {
        counts.refund_mismatch++;
        await log(admin, {
          runDate, kind: "refund_mismatch", severity: "error",
          paymentIntentId: pi.id, matchId, playerId,
          stripeAmountCents: stripeRefunded, ledgerAmountCents: ledgerRefunded,
          detail: "Refunded amount differs between Stripe and the ledger.",
        });
      }
    }

    if (!page.has_more) break;
    startingAfter = (page.data as any[])[page.data.length - 1]?.id;
    if (!startingAfter) break;
  }

  // ── Pass 2: ledger → Stripe ───────────────────────────────────────────────
  // Ledger rows marked succeeded yesterday that we didn't see in Stripe's list.
  const { data: ledgerRows } = await admin
    .from("payments")
    .select("stripe_payment_intent_id, amount_cents")
    .eq("status", "succeeded")
    .gte("created_at", start.toISOString())
    .lt("created_at", end.toISOString());

  for (const row of (ledgerRows ?? []) as any[]) {
    const pid: string | null = row.stripe_payment_intent_id;
    if (!pid || seenPI.has(pid)) continue;
    try {
      const pi = await stripe.paymentIntents.retrieve(pid);
      if (pi.status !== "succeeded") {
        counts.status_mismatch++;
        await log(admin, {
          runDate, kind: "status_mismatch", severity: "error",
          paymentIntentId: pid, ledgerAmountCents: row.amount_cents,
          detail: `Ledger says succeeded but Stripe status is "${pi.status}".`,
        });
      }
    } catch (e) {
      counts.ledger_without_stripe++;
      await log(admin, {
        runDate, kind: "ledger_without_stripe", severity: "error",
        paymentIntentId: pid, ledgerAmountCents: row.amount_cents,
        detail: `Ledger says succeeded but Stripe has no such PaymentIntent: ${msg(e)}`,
      });
    }
  }

  return new Response(JSON.stringify({ runDate, counts }), {
    headers: { "Content-Type": "application/json" },
  });
});

interface Finding {
  runDate: string;
  kind: string;
  severity: string;
  paymentIntentId?: string | null;
  matchId?: string | null;
  playerId?: string | null;
  stripeAmountCents?: number | null;
  ledgerAmountCents?: number | null;
  detail?: string;
}

async function log(admin: any, f: Finding): Promise<void> {
  await admin.from("reconciliation_log").upsert({
    run_date: f.runDate,
    kind: f.kind,
    severity: f.severity,
    payment_intent_id: f.paymentIntentId ?? null,
    match_id: f.matchId ?? null,
    player_id: f.playerId ?? null,
    stripe_amount_cents: f.stripeAmountCents ?? null,
    ledger_amount_cents: f.ledgerAmountCents ?? null,
    detail: f.detail ?? null,
  }, { onConflict: "run_date,payment_intent_id,kind" });
}

function msg(e: unknown): string {
  return String((e as { message?: string })?.message ?? e);
}
