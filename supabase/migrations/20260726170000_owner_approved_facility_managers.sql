-- Facility managers are always owner-approved.
--
-- An existing manager may operate only the facilities explicitly assigned to
-- them. Creating a facility must not silently create a new manager assignment.
-- Only an app admin or an explicitly designated portal operator may provision a
-- facility; the owner then assigns its manager through admin_add_manager.

revoke insert, update, delete on public.facility_managers
    from anon, authenticated;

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
    v_n           integer := 0;
begin
    if v_uid is null then
        raise exception 'Not authenticated.';
    end if;

    if not (
        public.is_admin()
        or exists (
            select 1
              from public.portal_operators po
             where po.user_id = v_uid
        )
    ) then
        raise exception 'Only an approved facility operator can create facilities.'
            using errcode = '42501';
    end if;

    v_name := nullif(trim(payload->>'name'), '');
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

    v_city := nullif(trim(payload->>'city'), '');
    v_phone := nullif(trim(payload->>'contact_phone'), '');
    v_photo := nullif(trim(payload->>'photo_url'), '');

    if payload->'fields' is null
       or jsonb_typeof(payload->'fields') <> 'array'
       or jsonb_array_length(payload->'fields') < 1 then
        raise exception 'At least one field is required.';
    end if;

    insert into public.facilities (
        name, address, city, latitude, longitude, contact_phone, photo_url, status
    )
    values (
        v_name, v_address, v_city, v_lat, v_lng, v_phone, v_photo, 'draft'
    )
    returning id into v_facility_id;

    -- Deliberately no facility_managers insert here. Manager access is granted
    -- only by the admin-only admin_add_manager RPC after owner approval.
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

        insert into public.fields (
            facility_id, name, size, surface, default_price, is_active
        )
        values (
            v_facility_id,
            coalesce(nullif(trim(v_field->>'name'), ''), 'Field ' || v_n),
            v_field->>'size',
            v_field->>'surface',
            (v_field->>'default_price')::numeric,
            coalesce((v_field->>'is_active')::boolean, true)
        )
        returning id into v_field_id;

        if v_field->'rules' is not null
           and jsonb_typeof(v_field->'rules') = 'array' then
            for v_rule in select * from jsonb_array_elements(v_field->'rules')
            loop
                if v_rule->>'weekday' is null
                   or v_rule->>'start_minute' is null
                   or v_rule->>'end_minute' is null
                   or v_rule->>'slot_minutes' is null then
                    raise exception
                        'Field %: each availability rule needs weekday, start_minute, end_minute, slot_minutes.',
                        v_n;
                end if;

                insert into public.availability_rules (
                    field_id, weekday, start_minute, end_minute,
                    slot_minutes, price, active
                )
                values (
                    v_field_id,
                    (v_rule->>'weekday')::integer,
                    (v_rule->>'start_minute')::integer,
                    (v_rule->>'end_minute')::integer,
                    (v_rule->>'slot_minutes')::integer,
                    nullif(v_rule->>'price', '')::numeric,
                    coalesce((v_rule->>'active')::boolean, true)
                );
            end loop;
        end if;
    end loop;

    return v_facility_id;
end;
$function$;

revoke all on function public.create_facility_full(jsonb)
    from public, anon;
grant execute on function public.create_facility_full(jsonb)
    to authenticated;
