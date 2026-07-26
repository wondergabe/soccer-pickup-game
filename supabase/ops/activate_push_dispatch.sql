-- Run only after all four Supabase Function secrets exist:
-- APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY, APNS_BUNDLE_ID.
--
-- This deliberately lives outside migrations so deploying the schema cannot
-- begin delivery before Apple credentials and a real-device smoke test exist.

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
