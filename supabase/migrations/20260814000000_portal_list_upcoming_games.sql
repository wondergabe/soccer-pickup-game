-- Every upcoming game an operator might need to act on, with the roster and
-- payment facts needed to decide whether cancelling is safe.
--
-- `portal_list_upcoming_assigned_games` reads FROM operator_game_creation_audit,
-- so it only ever showed games published through the portal. Every game now
-- live predates that tooling, so the operator's list is empty and there is no
-- way to reach those games from the portal at all.
--
-- This lists matches directly and left-joins the audit purely for provenance.
-- It also returns the two counts a cancellation decision actually turns on:
-- how many players lose their spot, and how many of them paid — because
-- cancelling refunds real money.
--
-- Added alongside the old function rather than replacing it: changing a
-- function's output columns requires a drop, and the existing one is live.

create or replace function public.portal_list_upcoming_games()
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
    price_per_player integer,
    -- Confirmed players excluding the host: who actually loses a spot.
    joined_count integer,
    -- Players with a succeeded payment: who is owed a refund.
    paid_count integer,
    -- True when kickr published this game through the portal.
    operator_created boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or not public.is_portal_operator() then
        raise exception 'Not authorized: only a kickr operator can view games.'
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
        m.price_per_player,
        (
            select count(*)::integer
              from public.reservations r
             where r.match_id = m.id
               and r.status = 'confirmed'
               and r.player_id <> m.host_id
        ),
        (
            select count(*)::integer
              from public.payments pay
             where pay.match_id = m.id
               and pay.status = 'succeeded'
               and coalesce(pay.refunded_cents, 0) = 0
        ),
        audit.match_id is not null
    from public.matches m
    join public.slots s on s.id = m.slot_id
    join public.facilities fac on fac.id = s.facility_id
    left join public.fields fld on fld.id = s.field_id
    left join public.profiles p on p.id = m.host_id
    left join public.operator_game_creation_audit audit on audit.match_id = m.id
    where s.start_time > now()
      and m.status <> 'cancelled'
    order by s.start_time
    limit 200;
end;
$$;

revoke all on function public.portal_list_upcoming_games() from public, anon;
grant execute on function public.portal_list_upcoming_games()
    to authenticated, service_role;
