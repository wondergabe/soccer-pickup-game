# Payments backend (Apple Pay via Stripe)

Server side of the per-head join fee. Players authorize with Apple Pay in the
app; Stripe captures the charge; these functions verify it and create the
reservation. The Stripe **secret** key lives only here — never in the app.

## Layout

| Path | Purpose |
|------|---------|
| `migrations/20260713000000_payments.sql` | Original `payments` ledger and reservation RLS; superseded by the paid-reservation enforcement migration below |
| `migrations/20260726070000_sustainable_game_pricing.sql` | Purchased blocks, allocations, immutable retail snapshots, contribution guardrail, actual economics |
| `migrations/20260726172000_facility_manager_approvals.sql` | Owner-only manager approval/list RPCs with a durable approval audit |
| `migrations/20260726180000_paid_player_reservations.sql` | Positive player prices, explicit host exemptions, service-only reservation creation, and reusable payment attempts |
| `migrations/20260726190000_operational_schedulers.sql` | Automatic push delivery and nightly Stripe/Supabase reconciliation |
| `migrations/20260726200000_self_service_host_activation.sql` | Historical self-service activation behavior, superseded by manual approval |
| `migrations/20260730030000_manual_host_application_approval.sql` | Pending host applications with operator-only approval |
| `functions/create-join-payment/` | Creates a PaymentIntent from the immutable retail snapshot and rejects stale quotes |
| `functions/confirm-join/` | Verifies the PaymentIntent and confirms the paid reservation (instant path) |
| `functions/leave-paid-match/` | Applies the server refund policy, records the result, and releases the reservation |
| `functions/cancel-match/` | Host cancellation and refund fan-out |
| `functions/cancel-booking-block/` | Admin cancellation/refund fan-out for every game sharing purchased inventory |
| `functions/delete-account/` | Resolves bookings, removes/de-identifies account data, and disables the authenticated user's account |
| `functions/stripe-webhook/` | `payment_intent.succeeded` backstop (idempotent) |
| `functions/enforce-min-players/` | Scheduled minimum-player cancellation and refund retries |
| `functions/dispatch-push/` | Scheduled APNs delivery from the durable outbox |
| `functions/reconcile-payments/` | Nightly Stripe/Supabase revenue assurance and safe reservation recovery |
| `functions/_shared/` | Stripe/Supabase clients, `fulfillJoin`, pricing math (+ tests) |

## Deploy

```bash
# 1. Secrets (never commit these)
supabase secrets set STRIPE_SECRET_KEY=sk_test_...
supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...   # from the Stripe webhook you create below
supabase secrets set APNS_KEY_ID=... APNS_TEAM_ID=... APNS_BUNDLE_ID=...
# Set APNS_PRIVATE_KEY to the complete .p8 private key value.

# 2. Schema
supabase db push

# 3. Functions
supabase functions deploy create-join-payment
supabase functions deploy confirm-join
supabase functions deploy leave-paid-match
supabase functions deploy cancel-match
supabase functions deploy cancel-booking-block
supabase functions deploy delete-account
supabase functions deploy enforce-min-players --no-verify-jwt
supabase functions deploy dispatch-push --no-verify-jwt
supabase functions deploy reconcile-payments --no-verify-jwt
supabase functions deploy stripe-webhook --no-verify-jwt

# 4. Verify every function and shared contract
deno check supabase/functions/*/index.ts
deno test supabase/functions/_shared/*.test.ts
```

Feature 1 installs an immediately active conservative launch policy. Open slots
publish with an automatic price even when no purchased-block allocation exists.
Follow [`PRICING_DEPLOYMENT.md`](PRICING_DEPLOYMENT.md) when you want more
precise partition-level cost accounting; no activation or per-slot setup step is
required.

`SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` are injected
automatically into deployed functions — no need to set them.

The database migration creates the scheduler credential in Vault and sends it
directly to `enforce-min-players`, `dispatch-push`, and `reconcile-payments`.
There is no separate client-visible cron secret.

## Stripe dashboard

1. Enable **Apple Pay** (Settings → Payment methods) and register your Apple
   Merchant ID — Stripe manages the Apple Pay payment-processing certificate.
2. Add a **webhook endpoint** → URL `https://<project>.supabase.co/functions/v1/stripe-webhook`
   for `payment_intent.succeeded`, `payment_intent.payment_failed`,
   `charge.refunded`, and `charge.dispute.created`. Copy its signing secret into
   `STRIPE_WEBHOOK_SECRET` above.

## Reservation enforcement

Authenticated clients cannot insert reservations directly. A non-host reaches
`confirmed` only after the server verifies a succeeded payment for the exact
current snapshot, version, and positive player price. The host's server-created
reservation is recorded separately as `exempt_host`.
