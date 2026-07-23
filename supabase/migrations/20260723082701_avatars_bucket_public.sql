-- Make the `avatars` storage bucket public.
--
-- Symptom: picking a photo from the gallery appeared to do nothing — the image was
-- never shown. The upload was actually succeeding the whole time (objects were
-- landing in the bucket with the correct owner, and profiles.avatar_url was being
-- written); only the *read* was broken.
--
-- Cause: ProfileService.uploadAvatar builds the URL with getPublicURL() and persists
-- it permanently on profiles.avatar_url, but this bucket was created private.
-- Supabase Storage rejects the /object/public/<bucket>/... route for a private bucket
-- with 400 "Bucket not found" — the bucket's `public` flag is checked before, and
-- independently of, the "Avatars are publicly readable" RLS policy on storage.objects.
-- So AsyncImage silently rendered nothing.
--
-- Public (rather than signed URLs) is correct here:
--   * the URL is stored permanently in the DB, so it must not expire;
--   * rosters/AvatarStack render *other* players' avatars, so reads are broad;
--   * the existing storage.objects SELECT policy already grants read to `public`;
--   * the sibling `facility-photos` bucket is already public.

update storage.buckets
set public = true
where id = 'avatars';
