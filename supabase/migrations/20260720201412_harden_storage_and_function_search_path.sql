-- L1: scope avatar writes to the owner. Before, any authenticated user could
-- upload to or overwrite ANY object path in the public 'avatars' bucket (the
-- policies only checked bucket_id), letting one user deface another's avatar or
-- host arbitrary public files. Avatars are flat-named <uuid>.jpg with owner_id
-- set to the uploader (verified: every existing row has owner_id populated), so
-- scope by owner_id — naming-independent and case-safe.
drop policy if exists "Authenticated can upload avatars" on storage.objects;
drop policy if exists "Authenticated can update avatars" on storage.objects;

create policy "Users upload their own avatar"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and owner_id = (select auth.uid()::text));

create policy "Users update their own avatar"
  on storage.objects for update to authenticated
  using      (bucket_id = 'avatars' and owner_id = (select auth.uid()::text))
  with check (bucket_id = 'avatars' and owner_id = (select auth.uid()::text));

-- L2: 'facility-photos' is a PUBLIC bucket — public image URLs are served by the
-- storage CDN without RLS, so the broad public SELECT policy only enabled
-- anonymous *listing* of every file. Replace it with a manager-scoped read so the
-- portal can list a facility's own photos; public pages keep using public URLs.
-- (Mirrors the existing manager upload/replace/delete policies.)
drop policy if exists "facility photos are readable" on storage.objects;

create policy "Managers read own facility photos"
  on storage.objects for select to authenticated
  using (bucket_id = 'facility-photos' and can_manage_facility(facility_id_from_object(name)));

-- L3: pin a non-mutable search_path on is_peak_hour (it references no tables or
-- functions, so an empty search_path is safe and closes the advisor warning).
alter function public.is_peak_hour(dow integer, hour integer) set search_path = '';
