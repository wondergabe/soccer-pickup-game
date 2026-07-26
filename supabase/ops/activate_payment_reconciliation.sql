-- Run only after `reconcile-payments` is deployed with CRON_SECRET configured.
-- Uses the same Vault-backed scheduler secret as the push dispatcher.

select cron.unschedule('reconcile-payments-nightly')
 where exists (
    select 1 from cron.job where jobname = 'reconcile-payments-nightly'
 );

select cron.schedule(
    'reconcile-payments-nightly',
    '5 3 * * *',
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
