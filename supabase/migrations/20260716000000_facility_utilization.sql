-- Dead-Hours Radar: a dollarized hour-of-week utilization heatmap plus an
-- earnings summary for facility operators. Extends the facility_dashboard pattern.
--
-- Every reporting function is SECURITY DEFINER with search_path pinned to public
-- and authorizes the caller via the shared assert_can_manage_facility guard
-- (manager-of-facility or admin). Read-only, so they are marked STABLE. RLS is the
-- security boundary — the client is never trusted.
--
-- Money: payments.amount_cents / refunded_cents are integer cents; slots.base_price
-- is numeric DOLLARS (matches the Slot model), so it is multiplied by 100 and
-- rounded to cents wherever it feeds a *_cents output. All outputs are bigint cents.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 0. Facility timezone ----------------------------------------------------

-- Local IANA timezone used to bucket utilization into local hours. NOT NULL with a
-- sensible default so existing rows keep working; editable via update_facility.
alter table public.facilities
    add column if not exists timezone text not null default 'America/New_York';

-- Backfill any pre-existing NULLs defensively (the DEFAULT covers new rows).
update public.facilities set timezone = 'America/New_York' where timezone is null;

-- 1. Peak-hour classifier -------------------------------------------------

-- Standalone so the definition is testable and changeable in one place.
--   peak = weekday (Mon–Fri) 18:00–22:00, or weekend (Sat/Sun) 09:00–17:00.
-- dow is 0=Sun..6=Sat (matching extract(dow) and the AvailabilityRule model);
-- hour is the 0–23 local start hour. Half-open on the upper bound.
create or replace function public.is_peak_hour(dow integer, hour integer)
returns boolean
language sql
immutable
as $$
    select case
        when dow between 1 and 5 then hour >= 18 and hour < 22   -- weekday evenings
        when dow in (0, 6)       then hour >= 9  and hour < 17   -- weekend daytime
        else false
    end;
$$;

-- 2. Covering indexes (if missing) ---------------------------------------

-- NOTE: the slots time column is `start_time` (not `starts_at`, which is the
-- field_blackouts column); the index below is the one the task calls for.
create index if not exists slots_field_start_idx
    on public.slots (field_id, start_time);
create index if not exists payments_match_status_idx
    on public.payments (match_id, status);

-- 3. facility_utilization -------------------------------------------------

-- One row per (field_id, field_name, dow, hour_start) over the trailing p_weeks
-- weeks, bucketed by the slot's LOCAL start hour in the facility's timezone. dow
-- and hour are extracted from the SAME local timestamp so an 11pm slot never leaks
-- into the next day's column.
--
-- Column meaning:
--   slot_count     slots that started in the window in this bucket
--   claimed_count  slots with a live (non-cancelled) match
--   filled_count   slots whose live match reached min_players (confirmed >= min)
--   sellout_count  slots whose live match sold out (confirmed = player_cap, cap > 0)
--   gross_cents    succeeded payments net of refunds, via payments→matches→slots
--   unsold_cents   base_price (in cents) of past slots that never converted: still
--                  open / never claimed, OR claimed-then-cancelled and never refilled
create or replace function public.facility_utilization(p_facility_id uuid, p_weeks integer default 4)
returns table (
    field_id      uuid,
    field_name    text,
    dow           integer,
    hour_start    integer,
    slot_count    integer,
    claimed_count integer,
    filled_count  integer,
    sellout_count integer,
    gross_cents   bigint,
    unsold_cents  bigint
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

    select f.timezone into v_tz
    from public.facilities f
    where f.id = p_facility_id;

    if v_tz is null then
        raise exception 'Facility % does not exist.', p_facility_id;
    end if;

    return query
    with win_slots as (
        -- Past slots in the trailing window, bucketed by local dow/hour.
        select
            s.id                                                    as slot_id,
            s.field_id                                              as field_id,
            f.name                                                  as field_name,
            s.base_price                                            as base_price,
            extract(dow  from (s.start_time at time zone v_tz))::int as dow,
            extract(hour from (s.start_time at time zone v_tz))::int as hour_start
        from public.slots s
        join public.fields f on f.id = s.field_id
        where s.facility_id = p_facility_id
          and s.start_time >= now() - make_interval(weeks => p_weeks)
          and s.start_time <  now()
    ),
    live_match as (
        -- At most one live (non-cancelled) match per slot; its cap/min + confirmed.
        select
            ws.slot_id,
            m.id                                                     as match_id,
            m.player_cap                                             as player_cap,
            m.min_players                                            as min_players,
            count(*) filter (where r.status = 'confirmed')::int      as confirmed_count
        from win_slots ws
        join public.matches m       on m.slot_id = ws.slot_id and m.status <> 'cancelled'
        left join public.reservations r on r.match_id = m.id
        group by ws.slot_id, m.id, m.player_cap, m.min_players
    ),
    slot_gross as (
        -- Net succeeded revenue attributed to the slot (all its matches).
        select
            ws.slot_id,
            coalesce(sum(p.amount_cents - p.refunded_cents), 0)::bigint as gross_cents
        from win_slots ws
        join public.matches m  on m.slot_id = ws.slot_id
        join public.payments p on p.match_id = m.id and p.status = 'succeeded'
        group by ws.slot_id
    ),
    slot_facts as (
        select
            ws.field_id,
            ws.field_name,
            ws.dow,
            ws.hour_start,
            (lm.match_id is not null)                                            as is_claimed,
            (lm.match_id is not null and lm.confirmed_count >= lm.min_players)   as is_filled,
            (lm.match_id is not null and lm.player_cap > 0
                and lm.confirmed_count = lm.player_cap)                          as is_sellout,
            coalesce(sg.gross_cents, 0)                                          as gross_cents,
            case
                when lm.match_id is null
                    then round(coalesce(ws.base_price, 0) * 100)::bigint
                else 0::bigint
            end                                                                  as unsold_cents
        from win_slots ws
        left join live_match lm on lm.slot_id = ws.slot_id
        left join slot_gross sg on sg.slot_id = ws.slot_id
    )
    select
        sf.field_id,
        sf.field_name,
        sf.dow,
        sf.hour_start,
        count(*)::int                              as slot_count,
        count(*) filter (where sf.is_claimed)::int as claimed_count,
        count(*) filter (where sf.is_filled)::int  as filled_count,
        count(*) filter (where sf.is_sellout)::int as sellout_count,
        coalesce(sum(sf.gross_cents), 0)::bigint   as gross_cents,
        coalesce(sum(sf.unsold_cents), 0)::bigint  as unsold_cents
    from slot_facts sf
    group by sf.field_id, sf.field_name, sf.dow, sf.hour_start;
end;
$$;

-- 4. facility_earnings_summary --------------------------------------------

-- Single row of dollarized period metrics. p_period in ('week','month','quarter')
-- selects a trailing window ending now(); period_start is that window's start.
--   gross_cents             succeeded payments net of refunds in the window
--   refunded_cents          refunds recorded on those succeeded payments
--   games_run               distinct live (non-cancelled) matches that started
--   players_served          distinct players with a confirmed reservation on them
--   recovered_offpeak_cents gross attributed to NOT is_peak_hour slots
--   unsold_cents            unsold inventory (same definition as facility_utilization)
create or replace function public.facility_earnings_summary(p_facility_id uuid, p_period text)
returns table (
    period_start            timestamptz,
    gross_cents             bigint,
    refunded_cents          bigint,
    games_run               integer,
    players_served          integer,
    recovered_offpeak_cents bigint,
    unsold_cents            bigint
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
    v_tz    text;
    v_start timestamptz;
begin
    perform public.assert_can_manage_facility(p_facility_id);

    select f.timezone into v_tz
    from public.facilities f
    where f.id = p_facility_id;

    if v_tz is null then
        raise exception 'Facility % does not exist.', p_facility_id;
    end if;

    v_start := case p_period
        when 'week'    then now() - interval '1 week'
        when 'month'   then now() - interval '1 month'
        when 'quarter' then now() - interval '3 months'
        else null
    end;

    if v_start is null then
        raise exception 'Unknown period: % (expected week, month, or quarter).', p_period;
    end if;

    return query
    with win_slots as (
        select
            s.id                                                    as slot_id,
            s.base_price                                            as base_price,
            extract(dow  from (s.start_time at time zone v_tz))::int as dow,
            extract(hour from (s.start_time at time zone v_tz))::int as hour_start
        from public.slots s
        where s.facility_id = p_facility_id
          and s.start_time >= v_start
          and s.start_time <  now()
    ),
    live_match as (
        select ws.slot_id, m.id as match_id
        from win_slots ws
        join public.matches m on m.slot_id = ws.slot_id and m.status <> 'cancelled'
    ),
    slot_gross as (
        select
            ws.slot_id,
            coalesce(sum(p.amount_cents - p.refunded_cents), 0)::bigint as net_cents,
            coalesce(sum(p.refunded_cents), 0)::bigint                  as refunded_cents
        from win_slots ws
        join public.matches m  on m.slot_id = ws.slot_id
        join public.payments p on p.match_id = m.id and p.status = 'succeeded'
        group by ws.slot_id
    ),
    slot_facts as (
        select
            ws.slot_id,
            coalesce(sg.net_cents, 0)      as net_cents,
            coalesce(sg.refunded_cents, 0) as refunded_cents,
            case when lm.match_id is null
                 then round(coalesce(ws.base_price, 0) * 100)::bigint
                 else 0::bigint end        as unsold_cents,
            public.is_peak_hour(ws.dow, ws.hour_start) as peak
        from win_slots ws
        left join live_match lm on lm.slot_id = ws.slot_id
        left join slot_gross sg on sg.slot_id = ws.slot_id
    )
    select
        v_start,
        coalesce(sum(sf.net_cents), 0)::bigint,
        coalesce(sum(sf.refunded_cents), 0)::bigint,
        (select count(distinct lm.match_id)::int from live_match lm),
        (
            select count(distinct r.player_id)::int
            from live_match lm
            join public.reservations r on r.match_id = lm.match_id and r.status = 'confirmed'
        ),
        coalesce(sum(sf.net_cents) filter (where not sf.peak), 0)::bigint,
        coalesce(sum(sf.unsold_cents), 0)::bigint
    from slot_facts sf;
end;
$$;
