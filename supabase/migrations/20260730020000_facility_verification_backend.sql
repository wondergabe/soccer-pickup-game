-- Facilities directory metadata + operator verification queue.
--
-- This is the forward-only production promotion of:
--   kickr-web/supabase/pending/20260721120000_facilities_directory_columns.sql
--   kickr-web/supabase/pending/20260721140000_facility_verification.sql
--
-- The web verification route was already deployed, but production did not have
-- the columns or RPCs it calls. Keep this migration additive and idempotent so
-- existing iOS facility reads remain compatible.

alter table public.facilities
  add column if not exists zip           text,
  add column if not exists facility_type text,
  add column if not exists tier          smallint,
  add column if not exists offerings     jsonb,
  add column if not exists source        text,
  add column if not exists verified      boolean not null default false,
  add column if not exists verified_at   timestamptz,
  add column if not exists verified_by   uuid;

create or replace function public.list_unverified_facilities()
returns setof public.facilities
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  if not public.is_portal_operator() then
    raise exception 'Not authorized: portal operator required.';
  end if;

  return query
    select f.*
    from public.facilities f
    where f.verified = false
      and f.status <> 'archived'
    order by coalesce(f.city, ''), f.name;
end;
$$;

create or replace function public.verify_facility(
  p_facility_id uuid,
  p_verified boolean
)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Not authenticated.';
  end if;
  if not public.is_portal_operator() then
    raise exception 'Not authorized: portal operator required.';
  end if;

  update public.facilities
  set verified = p_verified,
      verified_at = case when p_verified then now() else null end,
      verified_by = case when p_verified then v_uid else null end
  where id = p_facility_id;

  if not found then
    raise exception 'Facility not found.';
  end if;
end;
$$;

create or replace function public.update_facility_metadata(
  p_facility_id uuid,
  p_name text,
  p_address text,
  p_city text,
  p_zip text,
  p_facility_type text,
  p_tier smallint,
  p_offerings jsonb
)
returns void
language plpgsql
security definer
set search_path to ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  if not public.is_portal_operator() then
    raise exception 'Not authorized: portal operator required.';
  end if;
  if btrim(coalesce(p_name, '')) = '' then
    raise exception 'Name is required.';
  end if;
  if p_facility_type is not null
     and p_facility_type not in ('indoor_soccer', 'futsal', 'multi', 'rec_center') then
    raise exception 'Invalid facility_type: %', p_facility_type;
  end if;
  if p_tier is not null and (p_tier < 1 or p_tier > 3) then
    raise exception 'Invalid tier: %', p_tier;
  end if;

  update public.facilities
  set name = btrim(p_name),
      address = p_address,
      city = p_city,
      zip = p_zip,
      facility_type = p_facility_type,
      tier = p_tier,
      offerings = p_offerings
  where id = p_facility_id;

  if not found then
    raise exception 'Facility not found.';
  end if;
end;
$$;

revoke execute on function public.list_unverified_facilities()
  from public, anon;

grant execute on function public.list_unverified_facilities()
  to authenticated, service_role;

revoke execute on function public.verify_facility(uuid, boolean)
  from public, anon;

grant execute on function public.verify_facility(uuid, boolean)
  to authenticated, service_role;

revoke execute on function public.update_facility_metadata(
  uuid, text, text, text, text, text, smallint, jsonb
)
  from public, anon;

grant execute on function public.update_facility_metadata(
  uuid, text, text, text, text, text, smallint, jsonb
)
  to authenticated, service_role;
