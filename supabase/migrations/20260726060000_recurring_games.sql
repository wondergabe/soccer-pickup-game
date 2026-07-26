-- Recurring weekly games ("residencies")
--
-- Converts proven, repeat high-fill games into manager-approved weekly inventory.
-- This is intentionally NOT a player subscription: every generated occurrence
-- remains a normal match and players opt in + pay their share through the existing
-- payment flow.
--
-- Business safeguards:
--   * a manager must explicitly approve a server-detected candidate;
--   * candidates need at least 3 high-fill occurrences in the trailing 28 days;
--   * only a rolling two-game horizon is generated;
--   * ending a series stops new generation but keeps already-purchased field times;
--   * field blackouts and every overlapping slot take precedence.
--
-- The production host_match function is deliberately untouched. Its exact live
-- contract remains the source of truth for player-hosted games.

-- 1. Schema ----------------------------------------------------------------

do $$
begin
    if not exists (select 1 from pg_type where typname = 'slot_origin') then
        create type public.slot_origin as enum ('rule', 'manual', 'residency');
    end if;
    if not exists (select 1 from pg_type where typname = 'residency_status') then
        create type public.residency_status as enum ('active', 'paused', 'ended');
    end if;
end;
$$;

alter table public.slots
    add column if not exists origin public.slot_origin not null default 'rule';

create table if not exists public.residencies (
    id               uuid primary key default gen_random_uuid(),
    facility_id      uuid not null references public.facilities(id) on delete cascade,
    field_id         uuid not null references public.fields(id) on delete restrict,
    host_id          uuid not null references public.profiles(id) on delete restrict,
    weekday          smallint not null check (weekday between 0 and 6),
    start_minute     smallint not null check (start_minute between 0 and 1439),
    duration_minutes integer not null check (duration_minutes > 0),
    field_size       text not null,
    field_fee_cents  bigint not null check (field_fee_cents >= 0),
    skill_level      text not null,
    gender_mix       text not null,
    player_cap       integer not null check (player_cap > 0),
    min_players      integer not null check (min_players >= 0 and min_players <= player_cap),
    description      text,
    status           public.residency_status not null default 'active',
    source_match_id  uuid references public.matches(id) on delete set null,
    created_by       uuid not null references public.profiles(id) on delete restrict,
    created_at       timestamptz not null default now(),
    updated_at       timestamptz not null default now(),
    ended_at         timestamptz
);

alter table public.slots
    add column if not exists residency_id uuid
        references public.residencies(id) on delete set null;

create index if not exists residencies_facility_status_idx
    on public.residencies (facility_id, status);
create index if not exists slots_residency_start_idx
    on public.slots (residency_id, start_time)
    where residency_id is not null;
create unique index if not exists one_live_residency_per_field_time_idx
    on public.residencies (field_id, weekday, start_minute)
    where status in ('active', 'paused');

alter table public.residencies enable row level security;

drop policy if exists "Managers and hosts can read recurring games"
    on public.residencies;
create policy "Managers and hosts can read recurring games"
    on public.residencies for select to authenticated
    using (
        public.can_manage_facility(facility_id)
        or host_id = auth.uid()
    );

revoke all on table public.residencies from anon;
grant select on table public.residencies to authenticated, service_role;

-- 2. Candidate detection ---------------------------------------------------

create or replace function public.detect_residency_candidates(p_facility_id uuid)
returns table (
    host_id           uuid,
    host_name         text,
    field_id          uuid,
    field_name        text,
    weekday           integer,
    start_minute      integer,
    duration_minutes  integer,
    player_cap        integer,
    streak_length     integer,
    avg_fill          numeric,
    net_revenue_cents bigint,
    source_match_id   uuid
)
language plpgsql
stable
security definer
set search_path to ''
as $$
declare
    v_timezone text;
begin
    perform public.assert_can_manage_facility(p_facility_id);

    select f.timezone
      into v_timezone
      from public.facilities f
     where f.id = p_facility_id;

    if v_timezone is null then
        raise exception 'Facility not found.';
    end if;

    return query
    with occurrences as (
        select
            m.id as match_id,
            m.host_id,
            s.field_id,
            s.start_time,
            m.player_cap,
            extract(dow from s.start_time at time zone v_timezone)::integer as local_weekday,
            (
                extract(hour from s.start_time at time zone v_timezone)::integer * 60
                + extract(minute from s.start_time at time zone v_timezone)::integer
            ) as local_start_minute,
            (
                select count(*)::integer
                  from public.reservations r
                 where r.match_id = m.id
                   and r.status = 'confirmed'
            ) as confirmed_count,
            coalesce((
                select sum(p.amount_cents - coalesce(p.refunded_cents, 0))
                  from public.payments p
                 where p.match_id = m.id
                   and p.status = 'succeeded'
            ), 0)::bigint as net_cents
        from public.matches m
        join public.slots s on s.id = m.slot_id
        where s.facility_id = p_facility_id
          and s.field_id is not null
          and m.status <> 'cancelled'
          and m.player_cap > 0
          and s.start_time < now()
          and s.start_time >= now() - interval '28 days'
    ),
    high_fill as (
        select o.*,
               least(
                   1,
                   o.confirmed_count::numeric / o.player_cap::numeric
               ) as fill_rate
          from occurrences o
         where o.confirmed_count::numeric >= o.player_cap::numeric * 0.90
    ),
    proven as (
        select
            h.host_id,
            h.field_id,
            h.local_weekday,
            h.local_start_minute,
            count(*)::integer as hit_count,
            round(avg(h.fill_rate), 4) as average_fill,
            sum(h.net_cents)::bigint as revenue_cents,
            max(h.start_time) as latest_hit_at,
            (array_agg(h.match_id order by h.start_time desc))[1] as latest_match_id
        from high_fill h
        group by h.host_id, h.field_id, h.local_weekday, h.local_start_minute
    )
    select
        p.host_id,
        pr.display_name,
        p.field_id,
        fld.name,
        p.local_weekday,
        p.local_start_minute,
        round(extract(epoch from (src_slot.end_time - src_slot.start_time)) / 60)::integer,
        src.player_cap,
        p.hit_count,
        p.average_fill,
        p.revenue_cents,
        p.latest_match_id
    from proven p
    join public.matches src on src.id = p.latest_match_id
    join public.slots src_slot on src_slot.id = src.slot_id
    join public.fields fld on fld.id = p.field_id
    left join public.profiles pr on pr.id = p.host_id
    where p.hit_count >= 3
      and p.latest_hit_at >= now() - interval '10 days'
      and not exists (
          select 1
            from public.residencies existing
           where existing.field_id = p.field_id
             and existing.weekday = p.local_weekday
             and existing.start_minute = p.local_start_minute
             and existing.status in ('active', 'paused')
      )
    order by p.average_fill desc, p.hit_count desc, p.latest_hit_at desc;
end;
$$;

revoke all on function public.detect_residency_candidates(uuid)
    from public, anon;
grant execute on function public.detect_residency_candidates(uuid)
    to authenticated, service_role;

-- 3. Private match creation ------------------------------------------------
--
-- This mirrors the INSERT semantics of the live host_match function without
-- replacing it: matches rely on their live defaults and the host reservation
-- relies on the confirmed/any defaults. Only the trusted generation functions can
-- execute it.

create or replace function public._create_residency_match_for_slot(
    p_slot_id uuid,
    p_host_id uuid,
    p_skill_level text,
    p_gender_mix text,
    p_player_cap integer,
    p_min_players integer,
    p_description text
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
    v_match_id uuid;
    v_slot_status text;
begin
    if not exists (
        select 1
          from public.profiles
         where id = p_host_id
           and is_host is true
    ) then
        raise exception 'The recurring-game host is no longer approved.';
    end if;

    select s.status
      into v_slot_status
      from public.slots s
     where s.id = p_slot_id
       and s.residency_id is not null
     for update;

    if v_slot_status is null then
        raise exception 'Recurring slot not found.';
    end if;
    if v_slot_status <> 'claimed' then
        raise exception 'Recurring slot must already be claimed.';
    end if;

    insert into public.matches (
        slot_id, host_id, skill_level, gender_mix,
        player_cap, min_players, description
    )
    values (
        p_slot_id, p_host_id, p_skill_level, p_gender_mix,
        p_player_cap, p_min_players, p_description
    )
    returning id into v_match_id;

    insert into public.reservations (match_id, player_id)
    values (v_match_id, p_host_id);

    return v_match_id;
end;
$$;

revoke all on function public._create_residency_match_for_slot(
    uuid, uuid, text, text, integer, integer, text
) from public, anon, authenticated;

-- 4. Idempotent two-game generation ---------------------------------------

create or replace function public.generate_residency_games(p_residency_id uuid)
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
    r public.residencies;
    v_timezone text;
    v_created integer := 0;
    v_upcoming integer := 0;
    v_offset integer;
    v_local_day date;
    v_starts_at timestamptz;
    v_ends_at timestamptz;
    v_slot_id uuid;
begin
    select residency.*
      into r
      from public.residencies residency
     where residency.id = p_residency_id
     for update;

    if not found then
        raise exception 'Recurring series not found.';
    end if;
    if r.status = 'ended' then
        return 0;
    end if;

    if not exists (
        select 1
          from public.profiles p
         where p.id = r.host_id
           and p.is_host is true
    ) or not exists (
        select 1
          from public.fields fld
          join public.facilities fac on fac.id = fld.facility_id
         where fld.id = r.field_id
           and fld.facility_id = r.facility_id
           and fld.is_active is true
           and fac.status = 'active'
    ) then
        update public.residencies
           set status = 'paused',
               updated_at = now()
         where id = r.id;
        return 0;
    end if;

    -- A corrected host/field automatically resumes on the next nightly pass.
    if r.status = 'paused' then
        update public.residencies
           set status = 'active',
               updated_at = now()
         where id = r.id;
    end if;

    select facility.timezone
      into v_timezone
      from public.facilities facility
     where facility.id = r.facility_id;

    select count(*)::integer
      into v_upcoming
      from public.slots s
      join public.matches m on m.slot_id = s.id
     where s.residency_id = r.id
       and s.start_time > now()
       and m.status <> 'cancelled';

    if v_upcoming >= 2 then
        return 0;
    end if;

    for v_offset in 0..14 loop
        exit when v_upcoming >= 2;
        v_local_day := (now() at time zone v_timezone)::date + v_offset;
        if extract(dow from v_local_day)::integer <> r.weekday then
            continue;
        end if;

        v_starts_at := (
            v_local_day::timestamp
            + make_interval(mins => r.start_minute)
        ) at time zone v_timezone;
        v_ends_at := v_starts_at + make_interval(mins => r.duration_minutes);

        if v_starts_at <= now() then
            continue;
        end if;

        if exists (
            select 1
              from public.field_blackouts blackout
             where blackout.field_id = r.field_id
               and blackout.starts_at < v_ends_at
               and blackout.ends_at > v_starts_at
        ) then
            continue;
        end if;

        -- Covers idempotency and collisions with manually/rule-created inventory.
        if exists (
            select 1
              from public.slots existing
             where existing.field_id = r.field_id
               and existing.start_time < v_ends_at
               and existing.end_time > v_starts_at
        ) then
            continue;
        end if;

        insert into public.slots (
            facility_id, field_id, start_time, end_time, field_size,
            base_price, status, origin, residency_id
        )
        values (
            r.facility_id, r.field_id, v_starts_at, v_ends_at, r.field_size,
            r.field_fee_cents::double precision / 100.0,
            'claimed', 'residency', r.id
        )
        returning id into v_slot_id;

        perform public._create_residency_match_for_slot(
            v_slot_id,
            r.host_id,
            r.skill_level,
            r.gender_mix,
            r.player_cap,
            r.min_players,
            r.description
        );
        v_created := v_created + 1;
        v_upcoming := v_upcoming + 1;
    end loop;

    return v_created;
end;
$$;

revoke all on function public.generate_residency_games(uuid)
    from public, anon, authenticated;
grant execute on function public.generate_residency_games(uuid)
    to service_role;

-- 5. Manager approval + ending --------------------------------------------

create or replace function public.approve_residency_candidate(
    p_facility_id uuid,
    p_source_match_id uuid
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
    candidate record;
    source_match public.matches;
    source_slot public.slots;
    v_residency_id uuid;
begin
    perform public.assert_can_manage_facility(p_facility_id);

    select detected.*
      into candidate
      from public.detect_residency_candidates(p_facility_id) detected
     where detected.source_match_id = p_source_match_id;

    if not found then
        raise exception 'This game no longer qualifies for a weekly series.';
    end if;

    select m.* into source_match
      from public.matches m
     where m.id = p_source_match_id;
    select s.* into source_slot
      from public.slots s
     where s.id = source_match.slot_id;

    if source_slot.facility_id <> p_facility_id
       or source_slot.field_id <> candidate.field_id then
        raise exception 'Candidate does not belong to this facility.';
    end if;
    if not exists (
        select 1 from public.profiles p
         where p.id = candidate.host_id and p.is_host is true
    ) then
        raise exception 'The host is no longer approved.';
    end if;
    if not exists (
        select 1
          from public.fields fld
          join public.facilities fac on fac.id = fld.facility_id
         where fld.id = candidate.field_id
           and fld.facility_id = p_facility_id
           and fld.is_active is true
           and fac.status = 'active'
    ) then
        raise exception 'The field or facility is not active.';
    end if;

    insert into public.residencies (
        facility_id, field_id, host_id, weekday, start_minute,
        duration_minutes, field_size, field_fee_cents,
        skill_level, gender_mix, player_cap, min_players, description,
        source_match_id, created_by
    )
    values (
        p_facility_id,
        candidate.field_id,
        candidate.host_id,
        candidate.weekday,
        candidate.start_minute,
        candidate.duration_minutes,
        source_slot.field_size,
        round(source_slot.base_price * 100)::bigint,
        source_match.skill_level,
        source_match.gender_mix,
        source_match.player_cap,
        source_match.min_players,
        source_match.description,
        p_source_match_id,
        auth.uid()
    )
    returning id into v_residency_id;

    perform public.generate_residency_games(v_residency_id);
    return v_residency_id;
end;
$$;

revoke all on function public.approve_residency_candidate(uuid, uuid)
    from public, anon;
grant execute on function public.approve_residency_candidate(uuid, uuid)
    to authenticated, service_role;

create or replace function public.end_residency(p_residency_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
    v_facility_id uuid;
begin
    select r.facility_id
      into v_facility_id
      from public.residencies r
     where r.id = p_residency_id;

    if v_facility_id is null then
        raise exception 'Recurring series not found.';
    end if;

    perform public.assert_can_manage_facility(v_facility_id);

    update public.residencies
       set status = 'ended',
           ended_at = now(),
           updated_at = now()
     where id = p_residency_id
       and status <> 'ended';

    -- Deliberately do not cancel generated matches. Their field time has already
    -- been purchased; each one remains manageable through the normal game flow.
end;
$$;

revoke all on function public.end_residency(uuid) from public, anon;
grant execute on function public.end_residency(uuid)
    to authenticated, service_role;

-- 6. Manager-facing active-series list ------------------------------------

create or replace function public.list_residencies(p_facility_id uuid)
returns table (
    id             uuid,
    host_name      text,
    field_name     text,
    weekday        integer,
    start_minute   integer,
    player_cap     integer,
    status         text,
    next_game_at   timestamptz
)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
    perform public.assert_can_manage_facility(p_facility_id);

    return query
    select
        r.id,
        p.display_name,
        fld.name,
        r.weekday::integer,
        r.start_minute::integer,
        r.player_cap,
        r.status::text,
        (
            select min(s.start_time)
              from public.slots s
              left join public.matches m on m.slot_id = s.id
             where s.residency_id = r.id
               and s.start_time > now()
               and coalesce(m.status, 'open') <> 'cancelled'
        )
    from public.residencies r
    join public.fields fld on fld.id = r.field_id
    left join public.profiles p on p.id = r.host_id
    where r.facility_id = p_facility_id
      and r.status in ('active', 'paused')
    order by r.weekday, r.start_minute;
end;
$$;

revoke all on function public.list_residencies(uuid) from public, anon;
grant execute on function public.list_residencies(uuid)
    to authenticated, service_role;

-- 7. Nightly rolling-horizon maintenance ----------------------------------

create or replace function public.generate_all_residency_games()
returns integer
language plpgsql
security definer
set search_path to ''
as $$
declare
    v_id uuid;
    v_created integer := 0;
begin
    for v_id in
        select r.id
          from public.residencies r
         where r.status in ('active', 'paused')
    loop
        v_created := v_created + public.generate_residency_games(v_id);
    end loop;
    return v_created;
end;
$$;

revoke all on function public.generate_all_residency_games()
    from public, anon, authenticated;
grant execute on function public.generate_all_residency_games()
    to service_role;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('generate-recurring-games-nightly')
         where exists (
             select 1 from cron.job
              where jobname = 'generate-recurring-games-nightly'
         );
        perform cron.schedule(
            'generate-recurring-games-nightly',
            '17 4 * * *',
            $cron$select public.generate_all_residency_games();$cron$
        );
    end if;
end;
$$;
