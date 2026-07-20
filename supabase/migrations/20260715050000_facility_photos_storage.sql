-- Facility photo Storage: a public `facility-photos` bucket + RLS so a facility's
-- managers (or an admin) can upload/replace its images, while anyone can view them.
--
-- The app uploads to object names keyed by facility id:
--     "<facilityId>.jpg"            (hero photo  → facilities.photo_url)
--     "<facilityId>-entrance.jpg"   (entrance    → facilities.entrance_photo_url)
-- so the write policies parse the leading UUID out of the object name and check
-- can_manage_facility() on it. Reuses the boolean guard from the RLS migration.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. Bucket (public read) --------------------------------------------------

insert into storage.buckets (id, name, public)
values ('facility-photos', 'facility-photos', true)
on conflict (id) do nothing;

-- 2. Helper: pull the facility id out of an object name --------------------

-- Returns the leading UUID of a "<uuid>....". NULL when the name doesn't start
-- with a UUID, so a bad name simply fails the manager check (deny), never errors.
create or replace function public.facility_id_from_object(object_name text)
returns uuid
language sql
immutable
security definer
set search_path = public
as $$
    select (regexp_match(
        object_name,
        '^([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})'
    ))[1]::uuid;
$$;

-- 3. Policies on storage.objects (RLS is already enabled by Supabase) ------

-- Public read (matches the public bucket; explicit so it's obvious).
drop policy if exists "facility photos are readable" on storage.objects;
create policy "facility photos are readable"
    on storage.objects for select
    using (bucket_id = 'facility-photos');

-- Insert: only a manager of the named facility (or an admin).
drop policy if exists "managers upload facility photos" on storage.objects;
create policy "managers upload facility photos"
    on storage.objects for insert to authenticated
    with check (
        bucket_id = 'facility-photos'
        and public.can_manage_facility(public.facility_id_from_object(name))
    );

-- Update: the app uploads with upsert, which overwrites an existing object.
drop policy if exists "managers replace facility photos" on storage.objects;
create policy "managers replace facility photos"
    on storage.objects for update to authenticated
    using (
        bucket_id = 'facility-photos'
        and public.can_manage_facility(public.facility_id_from_object(name))
    )
    with check (
        bucket_id = 'facility-photos'
        and public.can_manage_facility(public.facility_id_from_object(name))
    );

-- Delete: managers may remove their facility's photos.
drop policy if exists "managers delete facility photos" on storage.objects;
create policy "managers delete facility photos"
    on storage.objects for delete to authenticated
    using (
        bucket_id = 'facility-photos'
        and public.can_manage_facility(public.facility_id_from_object(name))
    );
