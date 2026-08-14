-- kickr-booked venues: publish a game without a facility backend.
--
-- Most venues will never run their own availability engine. kickr reserves the
-- field on the venue's own system, publishes the game, and settles with the
-- venue afterwards (Toca Foothills in Lakewood works exactly this way). Those
-- venues need no availability rules, no slot generation, and no pricing
-- configuration — only an operator filling in one form.
--
-- Player pricing is unchanged: `attach_match_pricing_snapshot` derives the
-- retail price from `slots.base_price` whenever no explicit pricing plan
-- exists, so the field cost entered here is the only money input required.
--
-- This migration adds:
--   1. facilities.operating_model  — which venues use the fast path.
--   2. portal_create_booked_venue  — stand up such a venue in one call.
--   3. portal_list_bookable_facilities — the operator's venue picker.
--   4. portal_create_booked_game   — field (if needed) + slot + match + host
--      reservation + audit row, in one transaction.

-- 1. Operating model ---------------------------------------------------------

alter table public.facilities
    add column if not exists operating_model text not null default 'kickr_booked';

do $$
begin
    if not exists (
        select 1
          from pg_constraint
         where conrelid = 'public.facilities'::regclass
           and conname = 'facilities_operating_model_check'
    ) then
        alter table public.facilities
            add constraint facilities_operating_model_check
            check (operating_model in ('kickr_booked', 'partner_managed'));
    end if;
end
$$;

comment on column public.facilities.operating_model is
    'kickr_booked: kickr reserves field time on the venue''s own system and settles '
    'afterwards, so operators publish games directly. partner_managed: the venue runs '
    'its own fields, availability rules, and inventory through the portal.';

-- Every existing venue predates the portal's availability engine and is booked
-- by kickr by hand, so the column default is already the correct backfill.

-- Privileges on this table are enumerated per column, so a new column stays
-- invisible to PostgREST's `select *` until it is granted explicitly.
grant select (operating_model) on public.facilities to anon, authenticated;
grant select (operating_model),
      insert (operating_model),
      update (operating_model)
    on public.facilities to postgres, service_role;

create index if not exists facilities_operating_model_idx
    on public.facilities (operating_model)
    where status = 'active';

-- 2. Stand up a kickr-booked venue -------------------------------------------

-- Deliberately narrow: name, where it is, and the wall-clock timezone its
-- schedule is quoted in. Photos, nav aids, and directory metadata are edited
-- afterwards through the existing facility screens.
create or replace function public.portal_create_booked_venue(
    p_name text,
    p_city text,
    p_address text,
    p_timezone text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_name text := nullif(btrim(coalesce(p_name, '')), '');
    v_city text := nullif(btrim(coalesce(p_city, '')), '');
    v_address text := nullif(btrim(coalesce(p_address, '')), '');
    v_timezone text := coalesce(nullif(btrim(coalesce(p_timezone, '')), ''), 'America/Denver');
    v_facility_id uuid;
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can add a venue.'
            using errcode = '42501';
    end if;
    if v_name is null then
        raise exception 'Enter the venue name.';
    end if;
    if char_length(v_name) > 120 then
        raise exception 'Venue name must be 120 characters or fewer.';
    end if;
    if v_city is null then
        raise exception 'Enter the city.';
    end if;
    if not exists (
        select 1 from pg_catalog.pg_timezone_names tz where tz.name = v_timezone
    ) then
        raise exception 'Unknown timezone: %', v_timezone;
    end if;

    -- Re-submitting the same venue returns the existing row rather than
    -- creating a duplicate the games list would then show twice.
    select fac.id
      into v_facility_id
      from public.facilities fac
     where lower(fac.name) = lower(v_name)
       and lower(coalesce(fac.city, '')) = lower(coalesce(v_city, ''))
     limit 1;

    if v_facility_id is not null then
        update public.facilities
           set status = 'active',
               operating_model = 'kickr_booked',
               address = coalesce(v_address, address),
               timezone = v_timezone
         where id = v_facility_id;
        return v_facility_id;
    end if;

    insert into public.facilities (name, city, address, timezone, status, operating_model, source)
    values (v_name, v_city, v_address, v_timezone, 'active', 'kickr_booked', 'operator')
    returning id into v_facility_id;

    return v_facility_id;
end;
$$;

revoke all on function public.portal_create_booked_venue(text, text, text, text)
    from public, anon;
grant execute on function public.portal_create_booked_venue(text, text, text, text)
    to authenticated, service_role;

-- 3. Venue picker ------------------------------------------------------------

-- The most recent slot at each venue seeds the form's format and field cost, so
-- publishing next week's game at a familiar venue is a date change and nothing
-- else.
create or replace function public.portal_list_bookable_facilities()
returns table (
    facility_id uuid,
    name text,
    city text,
    timezone text,
    last_field_size text,
    last_field_cost double precision,
    upcoming_game_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can view bookable venues.'
            using errcode = '42501';
    end if;

    return query
    select
        fac.id,
        fac.name,
        fac.city,
        fac.timezone,
        recent.field_size,
        recent.base_price,
        coalesce(upcoming.game_count, 0)
    from public.facilities fac
    left join lateral (
        select s.field_size, s.base_price
          from public.slots s
         where s.facility_id = fac.id
         order by s.created_at desc, s.start_time desc
         limit 1
    ) recent on true
    left join lateral (
        select count(*)::integer as game_count
          from public.matches m
          join public.slots s on s.id = m.slot_id
         where s.facility_id = fac.id
           and s.start_time > now()
           and m.status <> 'cancelled'
    ) upcoming on true
    where fac.status = 'active'
      and fac.operating_model = 'kickr_booked'
    order by fac.name
    limit 300;
end;
$$;

revoke all on function public.portal_list_bookable_facilities()
    from public, anon;
grant execute on function public.portal_list_bookable_facilities()
    to authenticated, service_role;

-- 4. Publish a game ----------------------------------------------------------

-- The date and start time are the venue's wall clock, which is how field time
-- is actually quoted over the phone. The function converts them using the
-- venue's own timezone so an operator never reasons about UTC.
--
-- It shares `operator_game_creation_audit` with portal_create_assigned_game, so
-- both publication paths appear in one operational history and in
-- portal_list_upcoming_assigned_games.
create or replace function public.portal_create_booked_game(
    p_facility_id uuid,
    p_local_date date,
    p_local_start time,
    p_duration_minutes integer,
    p_field_size text,
    p_field_cost numeric,
    p_host_id uuid,
    p_skill_level text,
    p_gender_mix text,
    p_player_cap integer,
    p_min_players integer,
    p_description text,
    p_idempotency_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_actor uuid := auth.uid();
    v_facility record;
    v_request_data jsonb;
    v_request_sha256 text;
    v_audit public.operator_game_creation_audit;
    v_field_id uuid;
    v_field_name text;
    v_start timestamptz;
    v_end timestamptz;
    v_slot_id uuid := gen_random_uuid();
    v_match_id uuid;
begin
    if v_actor is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can publish games.'
            using errcode = '42501';
    end if;
    if p_idempotency_key is null then
        raise exception 'A valid request key is required.';
    end if;
    if p_facility_id is null then
        raise exception 'Choose a venue.';
    end if;
    if p_local_date is null or p_local_start is null then
        raise exception 'Choose a date and start time.';
    end if;
    if p_duration_minutes is null
       or p_duration_minutes < 30 or p_duration_minutes > 300 then
        raise exception 'Game length must be between 30 and 300 minutes.';
    end if;
    if coalesce(p_field_size, '') !~ '^[0-9]{1,2}v[0-9]{1,2}$' then
        raise exception 'Choose a valid format, like 5v5.';
    end if;
    if p_field_cost is null or p_field_cost < 0 or p_field_cost > 10000 then
        raise exception 'Field cost must be between $0 and $10,000.';
    end if;
    if p_host_id is null then
        raise exception 'Choose an approved host.';
    end if;
    if p_skill_level not in ('all', 'beginner', 'advanced') then
        raise exception 'Choose a valid game vibe.';
    end if;
    if p_gender_mix not in ('coed', 'mens', 'womens') then
        raise exception 'Choose a valid gender mix.';
    end if;
    if p_player_cap is null or p_player_cap < 2 or p_player_cap > 30 then
        raise exception 'Player cap must be between 2 and 30.';
    end if;
    if p_min_players is null or p_min_players < 2 then
        raise exception 'Minimum players must be at least 2.';
    end if;
    if p_min_players > p_player_cap then
        raise exception 'Minimum players cannot exceed the player cap.';
    end if;
    if char_length(coalesce(p_description, '')) > 1000 then
        raise exception 'Game details must be 1,000 characters or fewer.';
    end if;

    v_request_data := jsonb_build_object(
        'facility_id', p_facility_id,
        'local_date', p_local_date,
        'local_start', p_local_start,
        'duration_minutes', p_duration_minutes,
        'field_size', p_field_size,
        'field_cost', p_field_cost,
        'host_id', p_host_id,
        'skill_level', p_skill_level,
        'gender_mix', p_gender_mix,
        'player_cap', p_player_cap,
        'min_players', p_min_players,
        'description', nullif(btrim(coalesce(p_description, '')), '')
    );
    v_request_sha256 := encode(
        extensions.digest(
            pg_catalog.convert_to(v_request_data::text, 'UTF8'),
            'sha256'
        ),
        'hex'
    );

    -- Unlike the slot-picker path there is no pre-existing row to lock, so the
    -- request key itself is the lock. Without it a double submit could create
    -- two slots before either audit row became visible to the other.
    perform pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(v_actor::text || ':' || p_idempotency_key::text, 0)
    );

    select audit.*
      into v_audit
      from public.operator_game_creation_audit audit
     where audit.actor_id = v_actor
       and audit.client_key = p_idempotency_key;

    if found then
        if v_audit.request_sha256 <> v_request_sha256 then
            raise exception 'This request key was reused with different game data.';
        end if;
        if v_audit.match_id is not null
           and exists (select 1 from public.matches m where m.id = v_audit.match_id) then
            return v_audit.match_id;
        end if;
        raise exception 'The recorded game is no longer available. Start a new request.';
    end if;

    select fac.id, fac.timezone, fac.status::text as status, fac.operating_model
      into v_facility
      from public.facilities fac
     where fac.id = p_facility_id;

    if not found then
        raise exception 'Venue not found.';
    end if;
    if v_facility.status <> 'active' then
        raise exception 'That venue is not active yet.';
    end if;
    if v_facility.operating_model <> 'kickr_booked' then
        raise exception 'That venue manages its own inventory. Publish the game from its open slots instead.';
    end if;

    v_start := (p_local_date + p_local_start) at time zone v_facility.timezone;
    v_end := v_start + make_interval(mins => p_duration_minutes);

    if v_start <= now() then
        raise exception 'Pick a start time in the future.';
    end if;

    if not exists (
        select 1
          from public.profiles p
         where p.id = p_host_id
           and p.is_host is true
    ) then
        raise exception 'The selected host is not approved to host games.';
    end if;

    -- Serialize assignments for this host so two operators cannot concurrently
    -- pass the overlap check on different venues.
    perform pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_host_id::text, 0)
    );

    if exists (
        select 1
          from public.matches existing_match
          join public.slots existing_slot
            on existing_slot.id = existing_match.slot_id
         where existing_match.host_id = p_host_id
           and existing_match.status <> 'cancelled'
           and existing_slot.start_time < v_end
           and existing_slot.end_time > v_start
    ) then
        raise exception 'The selected host already has a game at this time.';
    end if;

    -- A kickr-booked venue keeps one field row per format purely so downstream
    -- code (which requires an active field) has something to point at.
    select fld.id
      into v_field_id
      from public.fields fld
     where fld.facility_id = p_facility_id
       and fld.is_active is true
       and fld.size = p_field_size
     order by fld.created_at
     limit 1;

    if v_field_id is null then
        select case
                   when exists (
                       select 1 from public.fields f2 where f2.facility_id = p_facility_id
                   ) then p_field_size || ' Field'
                   else 'Main Field'
               end
          into v_field_name;

        insert into public.fields (facility_id, name, size, default_price, is_active)
        values (p_facility_id, v_field_name, p_field_size, p_field_cost, true)
        returning id into v_field_id;
    end if;

    if exists (
        select 1
          from public.slots s
         where s.field_id = v_field_id
           and s.status <> 'cancelled'
           and s.start_time < v_end
           and s.end_time > v_start
    ) then
        raise exception 'That field is already booked for an overlapping time.';
    end if;

    insert into public.slots (
        id, facility_id, field_id, start_time, end_time,
        field_size, base_price, status, origin
    )
    values (
        v_slot_id, p_facility_id, v_field_id, v_start, v_end,
        p_field_size, p_field_cost, 'open', 'manual'
    );

    insert into public.matches (
        slot_id, host_id, skill_level, gender_mix,
        player_cap, min_players, description
    )
    values (
        v_slot_id, p_host_id, p_skill_level, p_gender_mix,
        p_player_cap, p_min_players,
        nullif(btrim(coalesce(p_description, '')), '')
    )
    returning id into v_match_id;

    update public.slots
       set status = 'claimed'
     where id = v_slot_id;

    insert into public.reservations (match_id, player_id)
    values (v_match_id, p_host_id);

    insert into public.operator_game_creation_audit (
        actor_id, client_key, slot_id, host_id,
        request_sha256, request_data, match_id, completed_at
    )
    values (
        v_actor, p_idempotency_key, v_slot_id, p_host_id,
        v_request_sha256, v_request_data, v_match_id, now()
    );

    return v_match_id;
end;
$$;

revoke all on function public.portal_create_booked_game(
    uuid, date, time, integer, text, numeric, uuid, text, text, integer, integer, text, uuid
) from public, anon;
grant execute on function public.portal_create_booked_game(
    uuid, date, time, integer, text, numeric, uuid, text, text, integer, integer, text, uuid
) to authenticated, service_role;
