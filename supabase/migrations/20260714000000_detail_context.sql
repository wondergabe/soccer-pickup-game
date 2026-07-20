-- Detail-page context: skill mix, getting-there details, host bio, tenure.
--
-- Adds the columns the game detail page reads to answer a first-timer's three
-- anxieties (who's playing / what to bring / where to go) plus light social proof
-- (host bio + games-played tenure). Every column is nullable or defaulted, so the
-- app degrades gracefully until a facility/host populates them.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. Facility "getting there" fields --------------------------------------

alter table public.facilities
    add column if not exists entrance_photo_url text,
    add column if not exists gate_code          text,
    add column if not exists parking_latitude   double precision,
    add column if not exists parking_longitude  double precision,
    add column if not exists parking_note        text;

-- gate_code is deliberately readable via the existing facilities select but has
-- no new client write path — it stays managed by facility admins / the dashboard.

-- 2. Profile bio + tenure -------------------------------------------------

alter table public.profiles
    add column if not exists bio          text,
    add column if not exists games_played integer not null default 0;

-- 3. games_played maintenance ---------------------------------------------

-- Truth = the count of a player's CONFIRMED reservations on matches whose slot
-- has already ended. Postgres can't fire a trigger on elapsed time, so the
-- authoritative refresh is the scheduled recompute below; the reservations
-- trigger only covers the edge case of confirming a spot on an already-past game.

create or replace function public.recompute_games_played()
returns void
language sql
security definer
set search_path = public
as $$
    update public.profiles p
    set games_played = coalesce(c.cnt, 0)
    from (
        select r.player_id, count(*) as cnt
        from public.reservations r
        join public.matches m on m.id = r.match_id
        join public.slots   s on s.id = m.slot_id
        where r.status = 'confirmed'
          and s.end_time < now()
        group by r.player_id
    ) c
    where c.player_id = p.id;
$$;

-- One-time backfill so existing players show their tenure immediately.
select public.recompute_games_played();

-- Edge-case trigger: recompute when a confirmed reservation is inserted/updated
-- for a game whose slot has already ended.
create or replace function public.bump_games_played_on_reservation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if new.status = 'confirmed'
       and exists (
           select 1
           from public.matches m
           join public.slots s on s.id = m.slot_id
           where m.id = new.match_id and s.end_time < now()
       ) then
        perform public.recompute_games_played();
    end if;
    return new;
end;
$$;

drop trigger if exists reservations_bump_games_played on public.reservations;
create trigger reservations_bump_games_played
    after insert or update of status on public.reservations
    for each row execute function public.bump_games_played_on_reservation();

-- Daily authoritative refresh so games "count" once they finish, even with no new
-- reservation activity. Guarded so the migration still applies where pg_cron is
-- unavailable (e.g. local dev) — schedule it manually there if desired.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule(
            'recompute-games-played-daily',
            '0 4 * * *',
            $cron$select public.recompute_games_played();$cron$
        );
    end if;
end;
$$;
