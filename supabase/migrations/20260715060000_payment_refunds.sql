-- Refund tracking for leave-paid-match.
--
-- The `payments.status` CHECK only allows pending/succeeded/failed, so rather than
-- overload it we record refunds in dedicated columns. A partial (50%) refund keeps
-- status = 'succeeded' with refunded_cents = half; a full refund sets refunded_cents
-- = amount_cents. `refunded_at` stamps that the leave was processed, which the edge
-- function uses to make retries idempotent after the reservation is deleted.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

alter table public.payments
    add column if not exists refunded_cents   integer not null default 0 check (refunded_cents >= 0),
    add column if not exists refunded_at       timestamptz,
    add column if not exists stripe_refund_id  text;
