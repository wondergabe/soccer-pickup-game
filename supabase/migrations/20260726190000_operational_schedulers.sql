-- Complete the server-owned operational loops. Durable push rows are delivered
-- every minute, and Stripe/Supabase payment state is reconciled nightly.

-- Retire the legacy client-side payment kill switch. Paid actions now depend on
-- authoritative game pricing and the live payment request, not a remote toggle.
delete from public.app_settings where key = 'payments_enabled';
drop policy if exists "app settings readable" on public.app_settings;
revoke select on public.app_settings from anon, authenticated;

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

select cron.unschedule('dispatch-push-1m')
where exists (
    select 1 from cron.job where jobname = 'dispatch-push-1m'
);

select cron.schedule(
    'dispatch-push-1m',
    '* * * * *',
    $cron$
    select net.http_post(
        url := 'https://xrduhifwueagtlwibhme.supabase.co/functions/v1/dispatch-push',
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

select cron.unschedule('reconcile-payments-nightly')
where exists (
    select 1 from cron.job where jobname = 'reconcile-payments-nightly'
);

select cron.schedule(
    'reconcile-payments-nightly',
    '15 7 * * *',
    $cron$
    select net.http_post(
        url := 'https://xrduhifwueagtlwibhme.supabase.co/functions/v1/reconcile-payments',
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
