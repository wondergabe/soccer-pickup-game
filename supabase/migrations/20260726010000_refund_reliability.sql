-- Make paid leaves and automatic cancellation refunds operationally reliable.
--
-- The Edge Functions use `processing` as a durable claim before Stripe is
-- called, so retries keep the original refund quote across policy boundaries.
-- Failed refunds on cancelled games remain discoverable for scheduled retries.
-- Paid waitlists are never promoted directly to confirmed by the legacy delete
-- trigger; recommendation #2 will add the full payment-offer queue experience.

-- 1. Durable refund state -------------------------------------------------

alter table public.payments
    drop constraint if exists payments_refund_status_check;

alter table public.payments
    add constraint payments_refund_status_check
    check (refund_status in ('processing', 'refunded', 'failed'));

-- 2. Retry queue for incomplete cancellation refunds ---------------------

create or replace function public.matches_requiring_refund_retry()
returns table (match_id uuid)
language sql
security definer
set search_path = ''
as $$
    select distinct p.match_id
      from public.payments p
      join public.matches m on m.id = p.match_id
     where m.status = 'cancelled'
       and p.status = 'succeeded'
       and coalesce(p.refunded_cents, 0) < p.amount_cents
     order by p.match_id
     limit 100;
$$;

revoke all on function public.matches_requiring_refund_retry() from public, anon, authenticated;
grant execute on function public.matches_requiring_refund_retry() to service_role;

-- 3. Never give a paid spot away during a reservation delete -------------

create or replace function public.promote_from_waitlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_cap int;
    v_confirmed int;
    v_next_id uuid;
    v_price numeric;
begin
    if old.status <> 'confirmed' then return null; end if;

    select m.player_cap, coalesce(s.base_price, 0)
      into v_cap, v_price
      from public.matches m
      join public.slots s on s.id = m.slot_id
     where m.id = old.match_id
       for update of m;

    -- Paid replacement spots require a fresh payment authorization. Do not
    -- silently convert an unpaid waitlist row into a confirmed reservation.
    if v_price > 0 then return null; end if;

    select count(*) into v_confirmed
      from public.reservations
     where match_id = old.match_id
       and status = 'confirmed';

    if v_confirmed < v_cap then
        select id into v_next_id
          from public.reservations
         where match_id = old.match_id
           and status = 'waitlist'
         order by created_at asc
         limit 1;

        if v_next_id is not null then
            update public.reservations
               set status = 'confirmed'
             where id = v_next_id;
        end if;
    end if;

    return null;
end;
$$;

revoke execute on function public.promote_from_waitlist() from public, anon, authenticated;

-- 4. Enable and schedule the two-hour minimum-player enforcer -------------

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

-- Generate once inside Postgres and keep the plaintext only in encrypted Vault.
-- Both the scheduler and Edge Function authorization RPC read the same value, so
-- no secret is copied through source control, shell history, or deployment logs.
do $$
begin
    if not exists (
        select 1 from vault.secrets where name = 'kickr_cron_secret'
    ) then
        perform vault.create_secret(
            gen_random_uuid()::text || gen_random_uuid()::text,
            'kickr_cron_secret',
            'Authenticates the minimum-player cancellation scheduler'
        );
    end if;
end;
$$;

create or replace function public.verify_minimum_enforcer_secret(p_secret text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        p_secret <> ''
        and p_secret = (
            select decrypted_secret
              from vault.decrypted_secrets
             where name = 'kickr_cron_secret'
             limit 1
        ),
        false
    );
$$;

revoke all on function public.verify_minimum_enforcer_secret(text) from public, anon, authenticated;
grant execute on function public.verify_minimum_enforcer_secret(text) to service_role;

select cron.unschedule('enforce-min-players-15m')
 where exists (
    select 1 from cron.job where jobname = 'enforce-min-players-15m'
 );

select cron.schedule(
    'enforce-min-players-15m',
    '*/15 * * * *',
    $cron$
    select net.http_post(
        url := 'https://xrduhifwueagtlwibhme.supabase.co/functions/v1/enforce-min-players',
        headers := jsonb_build_object(
            'Content-Type', 'application/json',
            'x-cron-secret', (
                select decrypted_secret
                  from vault.decrypted_secrets
                 where name = 'kickr_cron_secret'
                 limit 1
            )
        ),
        body := '{}'::jsonb
    );
    $cron$
);
