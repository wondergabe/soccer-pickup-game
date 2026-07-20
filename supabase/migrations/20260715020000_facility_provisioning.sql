-- Facility provisioning: create a full facility in one atomic call, and publish it.
--
-- Both functions are SECURITY DEFINER with search_path pinned to public and raise
-- plain, human-readable exceptions on any guard failure — matching the style of the
-- existing host_match / cancel_match RPCs. (Those bodies live in the dashboard, not
-- in source, so this mirrors the visible convention: definer + pinned search_path +
-- p_-prefixed args + `raise exception '…clear message…'`.)
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. create_facility_full -------------------------------------------------

-- Inserts a facility (status 'draft') + its fields + each field's availability
-- rules + a facility_managers row for the caller, all in one transaction. Any
-- raise rolls the whole thing back. Returns the new facility id.
--
-- Expected payload shape:
--   {
--     "name": "…", "address": "…", "latitude": 39.7, "longitude": -104.9,
--     "city": "…", "contact_phone": "…", "photo_url": "…",         -- optional
--     "fields": [
--       { "name": "Main Field", "size": "5v5", "surface": "turf",
--         "default_price": 150, "is_active": true,                 -- name/is_active optional
--         "rules": [                                               -- optional at creation
--           { "weekday": 1, "start_minute": 1080, "end_minute": 1320,
--             "slot_minutes": 90, "price": null, "active": true }
--         ] }
--     ]
--   }
create or replace function public.create_facility_full(payload jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid         uuid := auth.uid();
    v_name        text;
    v_address     text;
    v_city        text;
    v_phone       text;
    v_photo       text;
    v_lat         double precision;
    v_lng         double precision;
    v_facility_id uuid;
    v_field       jsonb;
    v_field_id    uuid;
    v_rule        jsonb;
    v_n           integer := 0;   -- field ordinal, for clear error messages
begin
    if v_uid is null then
        raise exception 'Not authenticated.';
    end if;

    -- Required scalars.
    v_name    := nullif(trim(payload->>'name'), '');
    v_address := nullif(trim(payload->>'address'), '');
    if v_name is null then
        raise exception 'Facility name is required.';
    end if;
    if v_address is null then
        raise exception 'Facility address is required.';
    end if;
    if payload->>'latitude' is null or payload->>'longitude' is null then
        raise exception 'Facility latitude and longitude are required.';
    end if;
    v_lat := (payload->>'latitude')::double precision;
    v_lng := (payload->>'longitude')::double precision;

    -- Optional scalars.
    v_city  := nullif(trim(payload->>'city'), '');
    v_phone := nullif(trim(payload->>'contact_phone'), '');
    v_photo := nullif(trim(payload->>'photo_url'), '');

    -- Need a non-empty fields array.
    if payload->'fields' is null
       or jsonb_typeof(payload->'fields') <> 'array'
       or jsonb_array_length(payload->'fields') < 1 then
        raise exception 'At least one field is required.';
    end if;

    -- Facility starts as a draft; it only reaches players via publish_facility.
    insert into public.facilities
        (name, address, city, latitude, longitude, contact_phone, photo_url, status)
    values
        (v_name, v_address, v_city, v_lat, v_lng, v_phone, v_photo, 'draft')
    returning id into v_facility_id;

    -- The creator becomes a manager of the facility.
    insert into public.facility_managers (user_id, facility_id)
    values (v_uid, v_facility_id);

    -- Fields, each with optional nested availability rules.
    for v_field in select * from jsonb_array_elements(payload->'fields')
    loop
        v_n := v_n + 1;

        if nullif(trim(v_field->>'size'), '') is null then
            raise exception 'Field %: size is required.', v_n;
        end if;
        if nullif(trim(v_field->>'surface'), '') is null then
            raise exception 'Field %: surface is required.', v_n;
        end if;
        if v_field->>'default_price' is null then
            raise exception 'Field %: default_price is required.', v_n;
        end if;

        insert into public.fields
            (facility_id, name, size, surface, default_price, is_active)
        values (
            v_facility_id,
            coalesce(nullif(trim(v_field->>'name'), ''), 'Field ' || v_n),
            v_field->>'size',
            v_field->>'surface',
            (v_field->>'default_price')::numeric,
            coalesce((v_field->>'is_active')::boolean, true)
        )
        returning id into v_field_id;

        if v_field->'rules' is not null and jsonb_typeof(v_field->'rules') = 'array' then
            for v_rule in select * from jsonb_array_elements(v_field->'rules')
            loop
                if v_rule->>'weekday'      is null
                   or v_rule->>'start_minute' is null
                   or v_rule->>'end_minute'   is null
                   or v_rule->>'slot_minutes' is null then
                    raise exception
                        'Field %: each availability rule needs weekday, start_minute, end_minute, slot_minutes.', v_n;
                end if;

                insert into public.availability_rules
                    (field_id, weekday, start_minute, end_minute, slot_minutes, price, active)
                values (
                    v_field_id,
                    (v_rule->>'weekday')::int,
                    (v_rule->>'start_minute')::int,
                    (v_rule->>'end_minute')::int,
                    (v_rule->>'slot_minutes')::int,
                    nullif(v_rule->>'price', '')::numeric,
                    coalesce((v_rule->>'active')::boolean, true)
                );
            end loop;
        end if;
    end loop;

    return v_facility_id;
end;
$$;

-- 2. publish_facility -----------------------------------------------------

-- Flips a draft facility to 'active' once it is complete, then materializes its
-- slots by REUSING the existing generate_slots RPC (never re-implemented here).
create or replace function public.publish_facility(p_facility_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_address      text;
    v_lat          double precision;
    v_lng          double precision;
    v_active_fields integer;
    v_rule_count    integer;
begin
    -- Manager-of-facility or admin. Reuses the shared guard from the prior migration.
    perform public.assert_can_manage_facility(p_facility_id);

    select address, latitude, longitude
    into v_address, v_lat, v_lng
    from public.facilities
    where id = p_facility_id;

    if not found then
        raise exception 'Facility % does not exist.', p_facility_id;
    end if;

    if nullif(trim(coalesce(v_address, '')), '') is null or v_lat is null or v_lng is null then
        raise exception 'Cannot publish: facility must have an address and coordinates.';
    end if;

    select count(*) into v_active_fields
    from public.fields
    where facility_id = p_facility_id and is_active;

    if v_active_fields < 1 then
        raise exception 'Cannot publish: facility needs at least one active field.';
    end if;

    select count(*) into v_rule_count
    from public.availability_rules r
    join public.fields f on f.id = r.field_id
    where f.facility_id = p_facility_id;

    if v_rule_count < 1 then
        raise exception 'Cannot publish: facility needs at least one availability rule.';
    end if;

    update public.facilities set status = 'active' where id = p_facility_id;

    -- Reuse the canonical generator (same 14-day lookahead the app uses). It is
    -- driven by active rules across the caller's managed fields, not a single
    -- facility id, so it is intentionally NOT re-implemented here.
    perform public.generate_slots(14);
end;
$$;
