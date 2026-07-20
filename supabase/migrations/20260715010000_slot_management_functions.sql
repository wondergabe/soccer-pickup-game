-- Manager slot tools: reprice an unclaimed slot, and regenerate a field's future
-- open slots from its rules.
--
-- Both functions are SECURITY DEFINER (they must read facility_managers / write
-- slots regardless of the caller's RLS), so each one authorizes the caller by
-- hand via auth.uid() before touching anything — a manager of the relevant
-- facility, or an admin. All state guards are enforced server-side; the client
-- cannot bypass them.
--
-- NOTE: the base `generate_slots` RPC body is not in source (it was created in the
-- dashboard), so `regenerate_slots` re-implements generation for a SINGLE field
-- rather than calling it — that keeps this function field-scoped and independent
-- of generate_slots' opaque/global behavior. The rule→slot bucketing here is
-- reconstructed from the AvailabilityRule model (weekday 0=Sunday, start/end/slot
-- minutes) and MUST be reconciled with the real generate_slots (esp. the timezone
-- it anchors day boundaries in) before relying on identical output.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 0. Shared caller guard --------------------------------------------------

-- Raises unless the current user manages p_facility_id or is an admin. Centralized
-- so both functions enforce exactly the same rule.
create or replace function public.assert_can_manage_facility(p_facility_id uuid)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
begin
    if v_uid is null then
        raise exception 'Not authenticated.';
    end if;

    if not exists (
        select 1 from public.facility_managers fm
        where fm.facility_id = p_facility_id and fm.user_id = v_uid
    ) and not exists (
        select 1 from public.profiles pr
        where pr.id = v_uid and pr.is_admin is true
    ) then
        raise exception 'Not authorized: you must manage this facility (or be an admin).';
    end if;
end;
$$;

-- 1. update_slot_price ----------------------------------------------------

-- Reprice a slot ONLY while it is still purely bookable: status='open', with no
-- reservations and no non-cancelled match attached. Any other state raises.
create or replace function public.update_slot_price(p_slot_id uuid, p_new_price numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_facility_id uuid;
    v_status      text;
begin
    if p_new_price is null or p_new_price < 0 then
        raise exception 'Price must be zero or greater.';
    end if;

    select facility_id, status into v_facility_id, v_status
    from public.slots
    where id = p_slot_id;

    if not found then
        raise exception 'Slot % does not exist.', p_slot_id;
    end if;

    -- Caller must manage this slot's facility (or be an admin).
    perform public.assert_can_manage_facility(v_facility_id);

    if v_status <> 'open' then
        raise exception 'Cannot reprice a slot that is not open (status is %).', v_status;
    end if;

    if exists (
        select 1
        from public.reservations r
        join public.matches m on m.id = r.match_id
        where m.slot_id = p_slot_id
    ) then
        raise exception 'Cannot reprice a slot that already has reservations.';
    end if;

    if exists (
        select 1 from public.matches m
        where m.slot_id = p_slot_id and m.status <> 'cancelled'
    ) then
        raise exception 'Cannot reprice a slot with a claimed game.';
    end if;

    update public.slots set base_price = p_new_price where id = p_slot_id;
end;
$$;

-- 2. regenerate_slots -----------------------------------------------------

-- Clears a field's FUTURE, still-open, unbooked slots and rebuilds them from the
-- field's active availability_rules, skipping any window that overlaps a blackout.
-- Past slots and anything claimed/reserved are never deleted. Returns the number
-- of slots created. 14-day lookahead, matching generate_slots.
create or replace function public.regenerate_slots(p_field_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_facility_id  uuid;
    v_size         text;
    v_default      numeric;
    v_created      integer := 0;
    v_day          timestamptz;
    v_start        timestamptz;
    v_end          timestamptz;
    v_cursor       integer;
    d              integer;
    r              record;
begin
    select facility_id, size, default_price
    into v_facility_id, v_size, v_default
    from public.fields
    where id = p_field_id;

    if not found then
        raise exception 'Field % does not exist.', p_field_id;
    end if;

    -- Caller must manage this field's facility (or be an admin).
    perform public.assert_can_manage_facility(v_facility_id);

    -- Purge only future, open, unbooked slots. Claimed/reserved and past slots stay.
    delete from public.slots s
    where s.field_id = p_field_id
      and s.start_time > now()
      and s.status = 'open'
      and not exists (
          select 1 from public.matches m
          where m.slot_id = s.id and m.status <> 'cancelled'
      )
      and not exists (
          select 1
          from public.reservations rr
          join public.matches mm on mm.id = rr.match_id
          where mm.slot_id = s.id
      );

    -- Rebuild from active rules over the next 14 days (day 0 = today).
    for r in
        select * from public.availability_rules
        where field_id = p_field_id and active
    loop
        for d in 0..13 loop
            v_day := date_trunc('day', now()) + make_interval(days => d);

            -- extract(dow) is 0=Sunday..6=Saturday, matching AvailabilityRule.weekday.
            if extract(dow from v_day)::int = r.weekday then
                v_cursor := r.start_minute;
                while v_cursor + r.slot_minutes <= r.end_minute loop
                    v_start := v_day + make_interval(mins => v_cursor);
                    v_end   := v_day + make_interval(mins => v_cursor + r.slot_minutes);
                    v_cursor := v_cursor + r.slot_minutes;

                    -- Future only.
                    if v_start <= now() then
                        continue;
                    end if;

                    -- Skip windows overlapping a blackout.
                    if exists (
                        select 1 from public.field_blackouts b
                        where b.field_id = p_field_id
                          and b.starts_at < v_end
                          and b.ends_at   > v_start
                    ) then
                        continue;
                    end if;

                    -- Don't duplicate a slot we intentionally kept (e.g. claimed).
                    if exists (
                        select 1 from public.slots s
                        where s.field_id = p_field_id and s.start_time = v_start
                    ) then
                        continue;
                    end if;

                    insert into public.slots
                        (facility_id, field_id, start_time, end_time, field_size, base_price, status)
                    values
                        (v_facility_id, p_field_id, v_start, v_end, v_size,
                         coalesce(r.price, v_default), 'open');

                    v_created := v_created + 1;
                end loop;
            end if;
        end loop;
    end loop;

    return v_created;
end;
$$;
