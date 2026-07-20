-- Host reputation: a maintained "games hosted" count for trust badges.
--
-- Mirrors recompute_games_played (detail_context migration): truth = the number of
-- a host's non-cancelled games whose slot has already ended. Backfilled once and
-- refreshed nightly; the game-detail host card reads it alongside host_rating.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

alter table public.profiles
    add column if not exists hosted_games_count integer not null default 0;

create or replace function public.recompute_hosted_games()
returns void
language sql
security definer
set search_path = public
as $$
    update public.profiles p
    set hosted_games_count = coalesce(c.cnt, 0)
    from (
        select m.host_id, count(*) as cnt
        from public.matches m
        join public.slots   s on s.id = m.slot_id
        where m.status <> 'cancelled'
          and s.end_time < now()
        group by m.host_id
    ) c
    where c.host_id = p.id;
$$;

-- One-time backfill so existing hosts show their history immediately.
select public.recompute_hosted_games();

-- Nightly refresh (guarded so the migration still applies without pg_cron).
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('recompute-hosted-games-daily')
            where exists (select 1 from cron.job where jobname = 'recompute-hosted-games-daily');
        perform cron.schedule(
            'recompute-hosted-games-daily',
            '15 4 * * *',
            $cron$select public.recompute_hosted_games();$cron$
        );
    end if;
end;
$$;
