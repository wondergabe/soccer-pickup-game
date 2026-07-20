-- Residency Engine: convert repeat-sellout games into standing weekly bookings
-- that auto-generate slots + matches, shown to the facility as committed recurring
-- revenue. Players keep paying per game through the unchanged payAndJoin flow.
--
-- Everything permission-sensitive is a SECURITY DEFINER RPC with search_path pinned
-- to public and guarded by assert_can_manage_facility. RLS is the security boundary.
--
-- Money: residencies.price_cents is integer cents; slots.base_price is numeric
-- DOLLARS (matches the Slot model), so slot generation divides by 100.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 0. Slot origin seam ------------------------------------------------------
--
-- The "Demand-Backed Slot Openings" work (slot_origin enum + slots.origin) is a
-- stated prerequisite but is not present in this repo's migrations, so it is added
-- here idempotently. If it already exists in the target DB these are no-ops.
do $$
begin
    if not exists (select 1 from pg_type where typname = 'slot_origin') then
        create type slot_origin as enum ('rule', 'manual', 'residency');
    end if;
end;
$$;

alter table public.slots
    add column if not exists origin slot_origin not null default 'rule';

-- 1. Residency status + table ---------------------------------------------

do $$
begin
    if not exists (select 1 from pg_type where typname = 'residency_status') then
        create type residency_status as enum ('proposed', 'active', 'paused', 'ended');
    end if;
end;
$$;

create table if not exists public.residencies (
    id              uuid primary key default gen_random_uuid(),
    facility_id     uuid not null references public.facilities(id),
    field_id        uuid not null references public.fields(id),
    host_id         uuid not null references public.profiles(id),
    dow             int  not null check (dow between 0 and 6),
    start_time      time not null,
    duration_minutes int not null check (duration_minutes > 0),
    field_size      text not null,
    price_cents     bigint not null check (price_cents >= 0),
    skill_level     text not null,
    gender_mix      text not null,
    player_cap      int  not null check (player_cap > 0),
    min_players     int  not null check (min_players >= 0),
    status          residency_status not null default 'proposed',
    source_match_id uuid references public.matches(id),
    created_by      uuid not null references public.profiles(id),
    created_at      timestamptz not null default now(),
    ended_at        timestamptz
);

create index if not exists residencies_facility_idx on public.residencies (facility_id);
create index if not exists residencies_field_dow_idx on public.residencies (field_id, dow, start_time);

-- RLS: managers (can_manage_facility) + the host may SELECT; only managers/admin
-- may INSERT/UPDATE. The host is read-only. Writes flow through the definer RPCs
-- below regardless, but these policies keep direct reads correct + safe.
alter table public.residencies enable row level security;

drop policy if exists "managers and host read residencies" on public.residencies;
create policy "managers and host read residencies"
    on public.residencies for select to authenticated
    using (public.can_manage_facility(facility_id) or host_id = auth.uid());

drop policy if exists "managers insert residencies" on public.residencies;
create policy "managers insert residencies"
    on public.residencies for insert to authenticated
    with check (public.can_manage_facility(facility_id));

drop policy if exists "managers update residencies" on public.residencies;
create policy "managers update residencies"
    on public.residencies for update to authenticated
    using (public.can_manage_facility(facility_id))
    with check (public.can_manage_facility(facility_id));

-- 2. Shared match-creation core (host_match refactor) ---------------------
--
-- NOTE: the live host_match body is not in source (it lives in the Supabase
-- dashboard), so this reconstructs it from its documented behavior — "claim the
-- slot, create the match, add the host to the roster, atomically" (see
-- MatchService.swift). The shared internals (create the match row + seat the host)
-- are extracted here so host_match AND generate_residency_games call ONE code path
-- and never duplicate logic. RECONCILE this reconstruction with the dashboard
-- definition before applying to production; host_match's external contract
-- (6 args, void return, slot open→claimed) is preserved.

create or replace function public._create_match_for_slot(
    p_slot_id     uuid,
    p_host_id     uuid,
    p_skill_level text,
    p_gender_mix  text,
    p_player_cap  int,
    p_min_players int,
    p_description text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_match_id uuid;
begin
    insert into public.matches
        (slot_id, host_id, skill_level, gender_mix, player_cap, min_players, description, status)
    values
        (p_slot_id, p_host_id, p_skill_level, p_gender_mix, p_player_cap, p_min_players, p_description, 'open')
    returning id into v_match_id;

    -- Seat the host on the roster (confirmed), matching host_match's documented behavior.
    insert into public.reservations (match_id, player_id, status, position)
    values (v_match_id, p_host_id, 'confirmed', 'any');

    return v_match_id;
end;
$$;

-- Reconstructed host_match: authorize, claim an OPEN slot, delegate to the core.
create or replace function public.host_match(
    p_slot_id     uuid,
    p_skill_level text,
    p_gender_mix  text,
    p_player_cap  int,
    p_min_players int,
    p_description text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid    uuid := auth.uid();
    v_status text;
begin
    if v_uid is null then
        raise exception 'Not authenticated.';
    end if;

    select status into v_status from public.slots where id = p_slot_id for update;
    if not found then
        raise exception 'Slot % does not exist.', p_slot_id;
    end if;
    if v_status <> 'open' then
        raise exception 'That slot is no longer open.';
    end if;

    perform public._create_match_for_slot(
        p_slot_id, v_uid, p_skill_level, p_gender_mix, p_player_cap, p_min_players, p_description);

    update public.slots set status = 'claimed' where id = p_slot_id;
end;
$$;

-- 3. detect_residency_candidates ------------------------------------------
--
-- Repeat-sellout tuples (host, field, local weekday, local clock time) worth
-- locking in. A match "hits" when confirmed reservations >= 90% of player_cap.
-- We look back 28 days (four weekly occurrences); requiring >= 3 hits inside that
-- window bakes in a one-skipped-week grace (mirrors PlayerStreaks' philosophy),
-- and the most-recent hit must be within 10 days so the streak is still hot. Tuples
-- that already have a live residency (proposed/active/paused) are excluded.
create or replace function public.detect_residency_candidates(p_facility_id uuid)
returns table (
    host_id          uuid,
    host_name        text,
    field_id         uuid,
    field_name       text,
    dow              int,
    start_time       time,
    duration_minutes int,
    field_size       text,
    price_cents      bigint,
    skill_level      text,
    gender_mix       text,
    player_cap       int,
    min_players      int,
    streak_length    int,
    avg_fill         numeric,
    revenue_cents    bigint,
    source_match_id  uuid
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
    v_tz text;
begin
    perform public.assert_can_manage_facility(p_facility_id);

    select f.timezone into v_tz from public.facilities f where f.id = p_facility_id;
    if v_tz is null then
        raise exception 'Facility % does not exist.', p_facility_id;
    end if;

    return query
    with occ as (
        -- One row per past match at this facility in the last 28 days, bucketed to
        -- its local weekday + clock time, with confirmed fill + net revenue.
        select
            m.id                                                        as match_id,
            m.host_id,
            s.field_id,
            s.field_size,
            m.player_cap,
            m.min_players,
            m.skill_level,
            m.gender_mix,
            s.base_price,
            s.start_time,
            (extract(dow  from (s.start_time at time zone v_tz)))::int   as dow,
            (s.start_time at time zone v_tz)::time                       as tod,
            round(extract(epoch from (s.end_time - s.start_time)) / 60)::int as duration_minutes,
            (select count(*) from public.reservations r
              where r.match_id = m.id and r.status = 'confirmed')::int   as confirmed,
            coalesce((
                select sum(p.amount_cents - p.refunded_cents)
                from public.payments p
                where p.match_id = m.id and p.status = 'succeeded'
            ), 0)::bigint                                                as net_cents
        from public.matches m
        join public.slots s on s.id = m.slot_id
        where s.facility_id = p_facility_id
          and m.status <> 'cancelled'
          and s.start_time <  now()
          and s.start_time >= now() - interval '28 days'
          and m.player_cap > 0
    ),
    hits as (
        select *, (confirmed::numeric >= 0.9 * player_cap) as is_hit
        from occ
    ),
    grouped as (
        select
            host_id, field_id, field_size, dow, tod,
            count(*) filter (where is_hit)                 as streak_length,
            avg(confirmed::numeric / player_cap) filter (where is_hit) as avg_fill,
            sum(net_cents) filter (where is_hit)           as revenue_cents,
            max(start_time) filter (where is_hit)          as last_hit_at,
            -- Representative params from the most recent hit.
            (array_agg(match_id        order by start_time desc) filter (where is_hit))[1] as source_match_id,
            (array_agg(player_cap      order by start_time desc) filter (where is_hit))[1] as player_cap,
            (array_agg(min_players     order by start_time desc) filter (where is_hit))[1] as min_players,
            (array_agg(skill_level     order by start_time desc) filter (where is_hit))[1] as skill_level,
            (array_agg(gender_mix      order by start_time desc) filter (where is_hit))[1] as gender_mix,
            (array_agg(base_price      order by start_time desc) filter (where is_hit))[1] as base_price,
            (array_agg(duration_minutes order by start_time desc) filter (where is_hit))[1] as duration_minutes
        from hits
        group by host_id, field_id, field_size, dow, tod
    )
    select
        g.host_id,
        pr.display_name,
        g.field_id,
        fl.name,
        g.dow,
        g.tod,
        g.duration_minutes,
        g.field_size,
        round(coalesce(g.base_price, 0) * 100)::bigint,
        g.skill_level,
        g.gender_mix,
        g.player_cap,
        g.min_players,
        g.streak_length::int,
        round(coalesce(g.avg_fill, 0), 4),
        coalesce(g.revenue_cents, 0)::bigint,
        g.source_match_id
    from grouped g
    join public.fields   fl on fl.id = g.field_id
    left join public.profiles pr on pr.id = g.host_id
    where g.streak_length >= 3
      and g.last_hit_at >= now() - interval '10 days'
      and not exists (
          select 1 from public.residencies rz
          where rz.field_id = g.field_id
            and rz.dow = g.dow
            and rz.start_time = g.tod
            and rz.status in ('proposed', 'active', 'paused')
      );
end;
$$;

-- 4. create_residency ------------------------------------------------------
--
-- Validates + inserts the residency as 'active', then generates the first 14-day
-- horizon of games. Returns the new row.
create or replace function public.create_residency(p jsonb)
returns public.residencies
language plpgsql
security definer
set search_path = public
as $$
declare
    v_facility_id uuid := (p->>'facility_id')::uuid;
    v_row public.residencies;
begin
    if v_facility_id is null then
        raise exception 'facility_id is required.';
    end if;
    perform public.assert_can_manage_facility(v_facility_id);

    if (p->>'field_id') is null or (p->>'host_id') is null then
        raise exception 'field_id and host_id are required.';
    end if;
    if (p->>'price_cents')::bigint is null or (p->>'price_cents')::bigint < 0 then
        raise exception 'price_cents must be zero or greater.';
    end if;
    if coalesce((p->>'player_cap')::int, 0) <= 0 then
        raise exception 'player_cap must be greater than zero.';
    end if;
    if coalesce((p->>'duration_minutes')::int, 0) <= 0 then
        raise exception 'duration_minutes must be greater than zero.';
    end if;

    insert into public.residencies (
        facility_id, field_id, host_id, dow, start_time, duration_minutes,
        field_size, price_cents, skill_level, gender_mix, player_cap, min_players,
        status, source_match_id, created_by
    ) values (
        v_facility_id,
        (p->>'field_id')::uuid,
        (p->>'host_id')::uuid,
        (p->>'dow')::int,
        (p->>'start_time')::time,
        (p->>'duration_minutes')::int,
        p->>'field_size',
        (p->>'price_cents')::bigint,
        p->>'skill_level',
        p->>'gender_mix',
        (p->>'player_cap')::int,
        coalesce((p->>'min_players')::int, 0),
        'active',
        nullif(p->>'source_match_id', '')::uuid,
        auth.uid()
    )
    returning * into v_row;

    perform public.generate_residency_games(v_row.id);

    return v_row;
end;
$$;

-- 5. generate_residency_games (idempotent) --------------------------------
--
-- For each weekly occurrence in the next 14 days with no overlapping slot, inserts
-- a claimed residency slot + a match via the shared core. Silently skips weeks that
-- collide with a blackout (that week is dark; the next generates) or with any
-- existing slot (idempotency + never double-booking rule-generated slots). Pauses
-- the residency and stops if the host has lost host status. Returns games created.
create or replace function public.generate_residency_games(p_residency_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    r         public.residencies;
    v_tz      text;
    v_is_host boolean;
    v_created int := 0;
    d         int;
    v_day     date;
    v_start   timestamptz;
    v_end     timestamptz;
    v_slot_id uuid;
begin
    select * into r from public.residencies where id = p_residency_id;
    if not found then
        raise exception 'Residency % does not exist.', p_residency_id;
    end if;

    -- Only active residencies generate.
    if r.status <> 'active' then
        return 0;
    end if;

    -- Host must still be a host; otherwise pause + flag and stop.
    select coalesce(is_host, false) into v_is_host from public.profiles where id = r.host_id;
    if not v_is_host then
        update public.residencies set status = 'paused' where id = r.id;
        return 0;
    end if;

    select f.timezone into v_tz from public.facilities f where f.id = r.facility_id;

    for d in 0..13 loop
        v_day := (now() at time zone v_tz)::date + d;

        -- extract(dow) is 0=Sunday..6=Saturday, matching residencies.dow.
        if extract(dow from v_day)::int = r.dow then
            -- Anchor the local wall-clock start in the facility timezone.
            v_start := (v_day + r.start_time) at time zone v_tz;
            v_end   := v_start + make_interval(mins => r.duration_minutes);

            -- Future only.
            if v_start <= now() then
                continue;
            end if;

            -- Skip weeks blacked out on this field (dark week; next one generates).
            if exists (
                select 1 from public.field_blackouts b
                where b.field_id = r.field_id
                  and b.starts_at < v_end
                  and b.ends_at   > v_start
            ) then
                continue;
            end if;

            -- Never double-book: skip if ANY slot overlaps (covers idempotent re-runs
            -- and collisions with rule-generated slots).
            if exists (
                select 1 from public.slots s
                where s.field_id = r.field_id
                  and s.start_time < v_end
                  and s.end_time   > v_start
            ) then
                continue;
            end if;

            insert into public.slots
                (facility_id, field_id, start_time, end_time, field_size, base_price, status, origin)
            values
                (r.facility_id, r.field_id, v_start, v_end, r.field_size,
                 r.price_cents::numeric / 100, 'claimed', 'residency')
            returning id into v_slot_id;

            perform public._create_match_for_slot(
                v_slot_id, r.host_id, r.skill_level, r.gender_mix,
                r.player_cap, r.min_players, null);

            v_created := v_created + 1;
        end if;
    end loop;

    return v_created;
end;
$$;

-- 6. end_residency ---------------------------------------------------------
--
-- Ends a residency; when p_cancel_future, cancels its future generated games
-- through the EXISTING cancel path so Stripe refund semantics come free. SQL can't
-- call Stripe, so — exactly like the enforce-min-players job — it fires the
-- cancel-match edge function per match via pg_net (guarded so the migration still
-- applies where pg_net is absent). The edge function refunds, then calls
-- cancel_match_cleanup. Requires app.cron_secret (see payment_cancellation.sql) and
-- that cancel-match honor the x-cron-secret service header for these calls.
create or replace function public.end_residency(p_residency_id uuid, p_cancel_future boolean)
returns public.residencies
language plpgsql
security definer
set search_path = public
as $$
declare
    r      public.residencies;
    v_row  public.residencies;
    v_has_net boolean;
    m      record;
begin
    select * into r from public.residencies where id = p_residency_id;
    if not found then
        raise exception 'Residency % does not exist.', p_residency_id;
    end if;
    perform public.assert_can_manage_facility(r.facility_id);

    update public.residencies
       set status = 'ended', ended_at = now()
     where id = p_residency_id
     returning * into v_row;

    if p_cancel_future then
        select exists (select 1 from pg_extension where extname = 'pg_net') into v_has_net;

        for m in
            select m.id
            from public.matches m
            join public.slots s on s.id = m.slot_id
            where s.origin = 'residency'
              and s.field_id = r.field_id
              and m.host_id = r.host_id
              and m.status <> 'cancelled'
              and s.start_time > now()
        loop
            if v_has_net then
                perform net.http_post(
                    url := 'https://xrduhifwueagtlwibhme.functions.supabase.co/cancel-match',
                    headers := jsonb_build_object(
                        'Content-Type', 'application/json',
                        'x-cron-secret', current_setting('app.cron_secret', true)
                    ),
                    body := jsonb_build_object('match_id', m.id, 'reason', 'Residency ended')
                );
            end if;
            -- Where pg_net is unavailable (e.g. local dev) the games remain and must
            -- be cancelled via the app's normal cancel path; we never bare-cancel here
            -- because that would skip refunds.
        end loop;
    end if;

    return v_row;
end;
$$;

-- 7. Nightly horizon maintenance ------------------------------------------
--
-- Mirrors the recompute_games_played pattern: extend every active residency's
-- rolling 14-day horizon nightly, alongside generate_slots. Guarded for envs
-- without pg_cron.
create or replace function public.generate_all_residency_games()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    rid uuid;
begin
    for rid in select id from public.residencies where status = 'active' loop
        perform public.generate_residency_games(rid);
    end loop;
end;
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule(
            'generate-residency-games-nightly',
            '15 4 * * *',
            $cron$select public.generate_all_residency_games();$cron$
        );
    end if;
end;
$$;
