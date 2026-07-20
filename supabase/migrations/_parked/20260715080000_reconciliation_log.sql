-- Nightly payment reconciliation log.
--
-- reconcile-payments (edge fn, pg_cron nightly) diffs Stripe against our ledger and
-- writes findings here for an admin to review in AdminView. Service-role writes only;
-- admins can read and mark rows resolved.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

create table if not exists public.reconciliation_log (
    id                  uuid primary key default gen_random_uuid(),
    run_date            date    not null,             -- the reconciled day (UTC)
    kind                text    not null
        check (kind in ('recovered', 'missing_reservation', 'ledger_without_stripe',
                        'status_mismatch', 'refund_mismatch')),
    severity            text    not null default 'warning'
        check (severity in ('info', 'warning', 'error')),
    payment_intent_id   text,
    match_id            uuid,
    player_id           uuid,
    stripe_amount_cents integer,
    ledger_amount_cents integer,
    detail              text,
    resolved            boolean not null default false,
    created_at          timestamptz not null default now(),
    -- One row per (day, PaymentIntent, finding) so a re-run upserts instead of piling up.
    unique (run_date, payment_intent_id, kind)
);

create index if not exists reconciliation_log_run_idx
    on public.reconciliation_log(run_date desc, created_at desc);

alter table public.reconciliation_log enable row level security;

-- Admin read-only surface for AdminView. There are deliberately NO insert policies,
-- so only the service role (the reconcile function) can write findings.
drop policy if exists "admins read reconciliation" on public.reconciliation_log;
create policy "admins read reconciliation"
    on public.reconciliation_log for select
    using (public.is_admin());

-- Admins may flip `resolved` once they've handled a finding.
drop policy if exists "admins resolve reconciliation" on public.reconciliation_log;
create policy "admins resolve reconciliation"
    on public.reconciliation_log for update to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- Schedule the nightly reconcile (03:00 UTC). Requires pg_cron + pg_net and the
-- shared secret GUC (see 20260715070000_payment_cancellation.sql):
--   alter database postgres set app.cron_secret = '<same value as CRON_SECRET>';
-- Guarded so the migration still applies where the extensions aren't present.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron')
       and exists (select 1 from pg_extension where extname = 'pg_net') then
        perform cron.unschedule('reconcile-payments-nightly')
            where exists (select 1 from cron.job where jobname = 'reconcile-payments-nightly');

        perform cron.schedule(
            'reconcile-payments-nightly',
            '0 3 * * *',
            $cron$
            select net.http_post(
                url := 'https://xrduhifwueagtlwibhme.functions.supabase.co/reconcile-payments',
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
