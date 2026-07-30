-- Operator-created games with explicit host assignment.
--
-- This is intentionally a portal-operator capability, not a facility-manager
-- or content-CMS capability. The browser never writes matches, reservations,
-- slots, or the audit table directly: one guarded function performs the full
-- publication transaction.

create extension if not exists pgcrypto with schema extensions;

-- Prod already has this helper, but keep the migration self-contained so a
-- fresh database can replay the canonical history without relying on a
-- dashboard-era definition.
create or replace function public.is_portal_operator()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
  select exists (
    select 1
      from public.portal_operators po
     where po.user_id = auth.uid()
  );
$function$;

revoke execute on function public.is_portal_operator() from public;
grant execute on function public.is_portal_operator()
    to anon, authenticated, service_role;

create table if not exists public.operator_game_creation_audit (
    actor_id        uuid not null,
    client_key      uuid not null,
    slot_id         uuid not null,
    host_id         uuid not null,
    request_sha256  text not null check (request_sha256 ~ '^[0-9a-f]{64}$'),
    request_data    jsonb not null,
    match_id        uuid references public.matches(id) on delete set null,
    created_at      timestamptz not null default now(),
    completed_at    timestamptz,
    primary key (actor_id, client_key)
);

create unique index if not exists operator_game_creation_audit_match_idx
    on public.operator_game_creation_audit(match_id)
    where match_id is not null;

create index if not exists operator_game_creation_audit_created_idx
    on public.operator_game_creation_audit(created_at desc);

alter table public.operator_game_creation_audit enable row level security;

drop policy if exists "portal operators read game creation audit"
    on public.operator_game_creation_audit;
create policy "portal operators read game creation audit"
    on public.operator_game_creation_audit
    for select
    to authenticated
    using (public.is_portal_operator());

revoke all on table public.operator_game_creation_audit
    from public, anon, authenticated;
grant select on table public.operator_game_creation_audit
    to authenticated;
grant all on table public.operator_game_creation_audit
    to service_role;

-- Open, future inventory the operator can publish. Facility managers never get
-- this cross-facility projection.
create or replace function public.portal_list_open_game_slots()
returns table (
    slot_id uuid,
    facility_id uuid,
    facility_name text,
    facility_timezone text,
    field_id uuid,
    field_name text,
    field_size text,
    start_time timestamptz,
    end_time timestamptz,
    base_price double precision
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can view game inventory.'
            using errcode = '42501';
    end if;

    return query
    select
        s.id,
        s.facility_id,
        fac.name,
        fac.timezone,
        fld.id,
        fld.name,
        s.field_size,
        s.start_time,
        s.end_time,
        s.base_price
    from public.slots s
    join public.facilities fac on fac.id = s.facility_id
    join public.fields fld on fld.id = s.field_id
    where s.status = 'open'
      and s.start_time > now()
      and fac.status = 'active'
      and fld.is_active is true
      and not exists (
          select 1 from public.matches m where m.slot_id = s.id
      )
    order by fac.name, s.start_time, fld.name
    limit 300;
end;
$$;

revoke all on function public.portal_list_open_game_slots()
    from public, anon;
grant execute on function public.portal_list_open_game_slots()
    to authenticated, service_role;

-- Host candidates are deliberately limited to profiles already approved for
-- hosting. Safety enforcement is repeated by the matches host-eligibility
-- trigger at creation time, so a newly restricted host fails closed.
create or replace function public.portal_list_approved_hosts()
returns table (
    user_id uuid,
    display_name text,
    host_rating numeric,
    hosted_games_count integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can view approved hosts.'
            using errcode = '42501';
    end if;

    return query
    select
        p.id,
        p.display_name,
        p.host_rating,
        p.hosted_games_count
    from public.profiles p
    where p.is_host is true
    order by p.display_name nulls last, p.id
    limit 500;
end;
$$;

revoke all on function public.portal_list_approved_hosts()
    from public, anon;
grant execute on function public.portal_list_approved_hosts()
    to authenticated, service_role;

-- The operations page shows only games published through this audited workflow,
-- not every player-hosted match in the marketplace.
create or replace function public.portal_list_upcoming_assigned_games()
returns table (
    match_id uuid,
    facility_name text,
    facility_timezone text,
    field_name text,
    field_size text,
    start_time timestamptz,
    end_time timestamptz,
    host_id uuid,
    host_name text,
    skill_level text,
    gender_mix text,
    player_cap integer,
    min_players integer,
    status text,
    price_per_player integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can view assigned games.'
            using errcode = '42501';
    end if;

    return query
    select
        m.id,
        fac.name,
        fac.timezone,
        coalesce(fld.name, 'Field'),
        s.field_size,
        s.start_time,
        s.end_time,
        m.host_id,
        p.display_name,
        m.skill_level,
        m.gender_mix,
        m.player_cap,
        m.min_players,
        m.status,
        m.price_per_player
    from public.operator_game_creation_audit audit
    join public.matches m on m.id = audit.match_id
    join public.slots s on s.id = m.slot_id
    join public.facilities fac on fac.id = s.facility_id
    left join public.fields fld on fld.id = s.field_id
    left join public.profiles p on p.id = m.host_id
    where s.start_time > now()
      and m.status <> 'cancelled'
    order by s.start_time
    limit 200;
end;
$$;

revoke all on function public.portal_list_upcoming_assigned_games()
    from public, anon;
grant execute on function public.portal_list_upcoming_assigned_games()
    to authenticated, service_role;

create or replace function public.portal_create_assigned_game(
    p_slot_id uuid,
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
    v_request_data jsonb;
    v_request_sha256 text;
    v_audit public.operator_game_creation_audit;
    v_slot_status text;
    v_slot_start timestamptz;
    v_slot_end timestamptz;
    v_field_id uuid;
    v_field_active boolean;
    v_facility_status text;
    v_match_id uuid;
begin
    if v_actor is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can create and assign games.'
            using errcode = '42501';
    end if;
    if p_idempotency_key is null then
        raise exception 'A valid idempotency key is required.';
    end if;
    if p_slot_id is null then
        raise exception 'Choose an available game slot.';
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
        'slot_id', p_slot_id,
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

    -- The insert/conflict/select-for-update pattern serializes simultaneous
    -- retries and proves that a key is never reused with different form data.
    insert into public.operator_game_creation_audit (
        actor_id,
        client_key,
        slot_id,
        host_id,
        request_sha256,
        request_data
    )
    values (
        v_actor,
        p_idempotency_key,
        p_slot_id,
        p_host_id,
        v_request_sha256,
        v_request_data
    )
    on conflict (actor_id, client_key) do nothing;

    select audit.*
      into v_audit
      from public.operator_game_creation_audit audit
     where audit.actor_id = v_actor
       and audit.client_key = p_idempotency_key
     for update;

    if v_audit.request_sha256 <> v_request_sha256 then
        raise exception 'This request key was reused with different game data.';
    end if;
    if v_audit.match_id is not null then
        if exists (
            select 1 from public.matches m where m.id = v_audit.match_id
        ) then
            return v_audit.match_id;
        end if;
        raise exception 'The recorded game is no longer available. Start a new request.';
    end if;

    if not exists (
        select 1
          from public.profiles p
         where p.id = p_host_id
           and p.is_host is true
    ) then
        raise exception 'The selected host is not approved to host games.';
    end if;

    -- Serialize operator assignments for this host so two operators cannot
    -- concurrently pass the overlap check on different slots.
    perform pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_host_id::text, 0)
    );

    select
        s.status,
        s.start_time,
        s.end_time,
        s.field_id,
        fld.is_active,
        fac.status::text
      into
        v_slot_status,
        v_slot_start,
        v_slot_end,
        v_field_id,
        v_field_active,
        v_facility_status
      from public.slots s
      join public.facilities fac on fac.id = s.facility_id
      left join public.fields fld on fld.id = s.field_id
     where s.id = p_slot_id
     for update of s;

    if not found then
        raise exception 'Game slot not found.';
    end if;
    if v_slot_status <> 'open' then
        raise exception 'The selected slot is no longer available.';
    end if;
    if v_slot_start <= now() then
        raise exception 'The selected slot has already started.';
    end if;
    if v_field_id is null or v_field_active is not true
       or v_facility_status <> 'active' then
        raise exception 'The selected field or facility is not active.';
    end if;

    if exists (
        select 1
          from public.matches existing_match
          join public.slots existing_slot
            on existing_slot.id = existing_match.slot_id
         where existing_match.host_id = p_host_id
           and existing_match.status <> 'cancelled'
           and existing_slot.start_time < v_slot_end
           and existing_slot.end_time > v_slot_start
    ) then
        raise exception 'The selected host already has a game at this time.';
    end if;

    insert into public.matches (
        slot_id,
        host_id,
        skill_level,
        gender_mix,
        player_cap,
        min_players,
        description
    )
    values (
        p_slot_id,
        p_host_id,
        p_skill_level,
        p_gender_mix,
        p_player_cap,
        p_min_players,
        nullif(btrim(coalesce(p_description, '')), '')
    )
    returning id into v_match_id;

    update public.slots
       set status = 'claimed'
     where id = p_slot_id;

    insert into public.reservations (match_id, player_id)
    values (v_match_id, p_host_id);

    update public.operator_game_creation_audit
       set match_id = v_match_id,
           completed_at = now()
     where actor_id = v_actor
       and client_key = p_idempotency_key;

    return v_match_id;
end;
$$;

revoke all on function public.portal_create_assigned_game(
    uuid, uuid, text, text, integer, integer, text, uuid
) from public, anon;
grant execute on function public.portal_create_assigned_game(
    uuid, uuid, text, text, integer, integer, text, uuid
) to authenticated, service_role;
