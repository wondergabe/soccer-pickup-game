-- Apple Pay / Stripe join fees.
--
-- Adds a `payments` ledger and tightens `reservations` so a player can only
-- self-insert a reservation for a FREE game. Paid games (base_price > 0) must be
-- joined through the `confirm-join` / `stripe-webhook` edge functions, which run
-- with the service role and only insert after Stripe confirms the charge.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. Payments ledger -------------------------------------------------------

create table if not exists public.payments (
    id                       uuid primary key default gen_random_uuid(),
    match_id                 uuid not null references public.matches(id) on delete cascade,
    player_id                uuid not null references auth.users(id)     on delete cascade,
    amount_cents             integer not null check (amount_cents >= 0),
    currency                 text    not null default 'usd',
    status                   text    not null default 'pending'
                             check (status in ('pending', 'succeeded', 'failed')),
    stripe_payment_intent_id text unique,
    created_at               timestamptz not null default now()
);

create index if not exists payments_player_idx on public.payments(player_id);
create index if not exists payments_match_idx  on public.payments(match_id);

alter table public.payments enable row level security;

-- Players may read only their own payment rows. There are deliberately NO
-- insert/update/delete policies, so writes are possible only via the service
-- role (the edge functions) — clients can never fabricate a "succeeded" row.
drop policy if exists "players read own payments" on public.payments;
create policy "players read own payments"
    on public.payments for select
    using (auth.uid() = player_id);

-- 2. "Is this game free?" helper ------------------------------------------

-- security definer so it can read slots.base_price regardless of the caller's
-- RLS; it only returns a boolean, never row data.
create or replace function public.match_is_free(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select coalesce(s.base_price, 0) = 0
    from public.matches m
    join public.slots   s on s.id = m.slot_id
    where m.id = p_match_id;
$$;

-- 3. Tighten reservations insert -----------------------------------------

-- NOTE: reconcile the dropped policy name with your existing one. The current
-- insert policy is assumed to allow a player to insert their own reservation.
-- We replace it so that self-insert is allowed ONLY for free games; paid games
-- are inserted by the edge functions (service role bypasses RLS).
drop policy if exists "players insert own reservation"        on public.reservations;
drop policy if exists "Players can insert their reservations"  on public.reservations;
drop policy if exists "Players can RSVP themselves"            on public.reservations;

create policy "players insert own reservation (free games only)"
    on public.reservations for insert
    to authenticated
    with check (
        auth.uid() = player_id
        and public.match_is_free(match_id)
    );
