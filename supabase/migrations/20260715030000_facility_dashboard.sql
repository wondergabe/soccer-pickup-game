-- Facility operator dashboard: one row of at-a-glance metrics for a facility.
--
-- SECURITY DEFINER with search_path pinned to public; the caller must manage the
-- facility (or be an admin), enforced by the shared assert_can_manage_facility
-- guard. Read-only, so it is marked STABLE.
--
-- Metric definitions:
--   upcoming_open_slots       open slots at the facility with start_time in the future
--   claimed_matches_upcoming  non-cancelled matches at the facility, kicking off in the future
--   confirmed_players_7d      confirmed reservations on non-cancelled matches whose slot
--                             started within the trailing 7 days [now()-7d, now())
--   fill_rate_7d              confirmed_players_7d / total player_cap of those same
--                             trailing-7-day matches; 0 when there are none
--
-- "Last 7 days" is defined on the match's slot start_time (games actually played in
-- the window), not on reservation timestamps — so confirmed_players_7d is exactly
-- the numerator of fill_rate_7d.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

create or replace function public.facility_dashboard(p_facility_id uuid)
returns table (
    upcoming_open_slots      integer,
    claimed_matches_upcoming integer,
    confirmed_players_7d     integer,
    fill_rate_7d             numeric
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
    -- Manager-of-facility or admin. Reuses the shared guard.
    perform public.assert_can_manage_facility(p_facility_id);

    return query
    with recent_matches as (
        -- Non-cancelled matches at this facility that kicked off in the last 7 days.
        select m.id, m.player_cap
        from public.matches m
        join public.slots  s on s.id = m.slot_id
        where s.facility_id = p_facility_id
          and m.status <> 'cancelled'
          and s.start_time >= now() - interval '7 days'
          and s.start_time <  now()
    ),
    recent_confirmed as (
        select count(*)::int as cnt
        from public.reservations r
        join recent_matches rm on rm.id = r.match_id
        where r.status = 'confirmed'
    ),
    recent_capacity as (
        select coalesce(sum(rm.player_cap), 0)::numeric as cap
        from recent_matches rm
    )
    select
        (
            select count(*)::int
            from public.slots s
            where s.facility_id = p_facility_id
              and s.status = 'open'
              and s.start_time > now()
        ),
        (
            select count(*)::int
            from public.matches m
            join public.slots s on s.id = m.slot_id
            where s.facility_id = p_facility_id
              and m.status <> 'cancelled'
              and s.start_time > now()
        ),
        (select cnt from recent_confirmed),
        case
            when (select cap from recent_capacity) > 0
            then round((select cnt from recent_confirmed)::numeric
                       / (select cap from recent_capacity), 4)
            else 0
        end;
end;
$$;
