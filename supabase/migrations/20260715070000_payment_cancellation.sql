-- Cancellation refunds + failure/dispute tracking + auto-cancel support.
--
--  • Richer payments ledger: per-refund status, error text, failed/disputed stamps.
--  • matches.cancellation_reason so the client can explain why a game went away.
--  • cancel_match_cleanup(): the DB-side cancel (status + reason + free slot + clear
--    roster) called by the cancel-match / enforce-min-players edge functions AFTER
--    they've issued Stripe refunds. Service-role only — end users cancel via the
--    edge function (which authorizes + refunds first), never this directly.
--  • matches_below_minimum(): matches starting within 2h that are under their
--    minimum, for the scheduled enforcer.
--  • pg_cron job (every 15 min) that pings the enforce-min-players function.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. Ledger columns -------------------------------------------------------

alter table public.payments
    add column if not exists refund_status text
        check (refund_status in ('refunded', 'failed')),
    add column if not exists refund_error  text,
    add column if not exists failed_at      timestamptz,
    add column if not exists disputed_at    timestamptz;

-- 2. Cancellation reason --------------------------------------------------

alter table public.matches
    add column if not exists cancellation_reason text;

-- 3. DB-side cancel cleanup (service-role only) ---------------------------

-- Marks the match cancelled with a reason, frees its slot to be hosted again, and
-- clears the roster. Refunds are handled by the calling edge function beforehand;
-- this is pure DB cleanup so both the manual and scheduled paths share it.
create or replace function public.cancel_match_cleanup(p_match_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_slot uuid;
begin
    select slot_id into v_slot from public.matches where id = p_match_id;

    update public.matches
       set status = 'cancelled',
           cancellation_reason = p_reason
     where id = p_match_id;

    if v_slot is not null then
        update public.slots set status = 'open' where id = v_slot;
    end if;

    -- Roster is cleared; payment rows persist (with their refund status) for the ledger.
    delete from public.reservations where match_id = p_match_id;
end;
$$;

revoke all on function public.cancel_match_cleanup(uuid, text) from public, anon, authenticated;
grant execute on function public.cancel_match_cleanup(uuid, text) to service_role;

-- 4. Matches under their minimum, ≤2h out --------------------------------

create or replace function public.matches_below_minimum()
returns table (match_id uuid, min_players int, confirmed int)
language sql
security definer
set search_path = public
as $$
    select m.id,
           m.min_players,
           (select count(*)::int from public.reservations r
             where r.match_id = m.id and r.status = 'confirmed') as confirmed
    from public.matches m
    join public.slots   s on s.id = m.slot_id
    where m.status <> 'cancelled'
      and m.min_players > 0
      and s.start_time >  now()
      and s.start_time <= now() + interval '2 hours'
      and (select count(*) from public.reservations r
            where r.match_id = m.id and r.status = 'confirmed') < m.min_players;
$$;

revoke all on function public.matches_below_minimum() from public, anon, authenticated;
grant execute on function public.matches_below_minimum() to service_role;

-- 5. Schedule the enforcer every 15 minutes ------------------------------

-- Requires pg_cron + pg_net. The function is guarded by a shared secret header
-- (CRON_SECRET on the function; app.cron_secret GUC here). Set the GUC once:
--   alter database postgres set app.cron_secret = '<same value as CRON_SECRET>';
-- Guarded so the migration still applies where the extensions aren't present.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron')
       and exists (select 1 from pg_extension where extname = 'pg_net') then
        perform cron.unschedule('enforce-min-players-15m')
            where exists (select 1 from cron.job where jobname = 'enforce-min-players-15m');

        perform cron.schedule(
            'enforce-min-players-15m',
            '*/15 * * * *',
            $cron$
            select net.http_post(
                url := 'https://xrduhifwueagtlwibhme.functions.supabase.co/enforce-min-players',
                headers := jsonb_build_object(
                    'Content-Type', 'application/json',
                    'x-cron-secret', current_setting('app.cron_secret', true)
                ),
                body := '{}'::jsonb
            );
            $cron$
        );
    end if;
end;
$$;
