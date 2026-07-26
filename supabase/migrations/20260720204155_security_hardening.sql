-- Backend hardening from the 2026-07-20 security audit (see SECURITY-AUDIT.md).
-- 1. create_facility_full: gate to facility accounts (portal operators / existing
--    managers) or app admins. Prevents any signed-up player from self-promoting
--    into a facility manager via this RPC.
-- 2. recompute_hosted_games: maintenance helper -> service_role only.
-- 3. is_peak_hour: pin search_path.

create or replace function public.create_facility_full(payload jsonb)
    returns uuid
    language plpgsql
    security definer
    set search_path to 'public'
as $function$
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

    -- Only provisioned facility accounts (portal operators / existing managers)
    -- or app admins may create facilities. Prevents any signed-up player from
    -- self-promoting into a facility manager via this RPC.
    if not (public.is_portal_admin(v_uid) or public.is_admin()) then
        raise exception 'Only facility operators can create facilities.'
            using errcode = '42501';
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
$function$;

revoke execute on function public.recompute_hosted_games() from authenticated;

alter function public.is_peak_hour(integer, integer) set search_path = '';
