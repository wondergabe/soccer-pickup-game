# Payments backend (Apple Pay via Stripe)

Server side of the per-head join fee. Players authorize with Apple Pay in the
app; Stripe captures the charge; these functions verify it and create the
reservation. The Stripe **secret** key lives only here — never in the app.

## Layout

| Path | Purpose |
|------|---------|
| `migrations/20260713000000_payments.sql` | `payments` ledger + RLS; restricts client reservation inserts to free games |
| `migrations/20260726070000_sustainable_game_pricing.sql` | Purchased blocks, allocations, immutable retail snapshots, contribution guardrail, actual economics |
| `functions/create-join-payment/` | Creates a PaymentIntent from the immutable retail snapshot and rejects stale quotes |
| `functions/confirm-join/` | Verifies the PaymentIntent + inserts the reservation (instant path) |
| `functions/cancel-booking-block/` | Admin cancellation/refund fan-out for every game sharing purchased inventory |
| `functions/stripe-webhook/` | `payment_intent.succeeded` backstop (idempotent) |
| `functions/_shared/` | Stripe/Supabase clients, `fulfillJoin`, pricing math (+ tests) |

## Deploy

```bash
# 1. Secrets (never commit these)
supabase secrets set STRIPE_SECRET_KEY=sk_test_...
supabase secrets set STRIPE_WEBHOOK_SECRET=whsec_...   # from the Stripe webhook you create below

# 2. Schema
supabase db push

# 3. Functions
supabase functions deploy create-join-payment
supabase functions deploy confirm-join
supabase functions deploy cancel-booking-block
supabase functions deploy enforce-min-players --no-verify-jwt
supabase functions deploy stripe-webhook --no-verify-jwt

# 4. Tests (optional)
deno test supabase/functions/_shared/pricing.test.ts
```

Feature 1 installs an immediately active conservative launch policy. Follow
[`PRICING_DEPLOYMENT.md`](PRICING_DEPLOYMENT.md) to configure purchased blocks
and paid launch inventory; no separate finance activation step is required.

`SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` are injected
automatically into deployed functions — no need to set them.

## Stripe dashboard

1. Enable **Apple Pay** (Settings → Payment methods) and register your Apple
   Merchant ID — Stripe manages the Apple Pay payment-processing certificate.
2. Add a **webhook endpoint** → URL `https://<project>.supabase.co/functions/v1/stripe-webhook`
   for `payment_intent.succeeded`, `payment_intent.payment_failed`,
   `charge.refunded`, and `charge.dispute.created`. Copy its signing secret into
   `STRIPE_WEBHOOK_SECRET` above.

## Reservation-insert RLS note

The migration replaces the reservation *insert* policy so authenticated users
can self-insert only for **free** games. Confirm the dropped policy name matches
your existing one (the migration tries two common names) before applying.
