-- Preset avatars for players and hosts.
--
-- Players choose from a fixed, app-bundled catalog instead of uploading a photo.
-- The motivation is App Store guideline 1.2: an uploaded avatar is user-generated
-- content shown to strangers, which obligates the app to filter it, take reports,
-- and block abusive users. A fixed catalog satisfies the filtering half by
-- construction — there is nothing to moderate and nothing to run.
--
-- Scope is players and hosts only. The `facility-photos` bucket and its manager
-- policies are deliberately untouched: those uploads come from vetted facility
-- operators through the web portal, not from the public.
--
-- Existing uploaded avatars are KEPT. `avatar_url` stays a valid column and those
-- profiles keep rendering their photo; the client resolves preset → legacy URL →
-- initials. That is why the new value lives in its own column rather than being
-- stuffed into `avatar_url` behind a "preset:" prefix — a dedicated column can be
-- CHECK-constrained to the exact catalog without invalidating legacy rows.

-- 1. The chosen avatar ---------------------------------------------------------

alter table public.profiles
  add column if not exists avatar_preset text;

comment on column public.profiles.avatar_preset is
  'Slug of the chosen preset avatar. Wins over avatar_url, which now only ever '
  'holds a legacy uploaded photo. Kept in sync with PresetAvatar.all in the iOS '
  'app and the matching renderer in kickr-web.';

-- The slug set is a published contract shared by three places: this constraint,
-- `PresetAvatar.all` (iOS, pinned by PresetAvatarTests), and the kickr-web
-- renderer. Changing it means changing all three.
alter table public.profiles
  drop constraint if exists profiles_avatar_preset_valid;

alter table public.profiles
  add constraint profiles_avatar_preset_valid
  check (
    avatar_preset is null
    or avatar_preset in (
      'ball', 'boot', 'gloves', 'bottle', 'cone',
      'corner-flag', 'pitch', 'jersey', 'stopwatch', 'armband'
    )
  );

-- 2. Close the upload path -----------------------------------------------------
--
-- This, not the client, is what actually stops new player images. The app no
-- longer has a photo picker, but without revoking write access any authenticated
-- caller could still push an object into the bucket and set avatar_url to it.
--
-- SELECT on the bucket is left alone on purpose, so the images already there keep
-- serving for the profiles that reference them.

drop policy if exists "Users upload their own avatar" on storage.objects;
drop policy if exists "Users update their own avatar" on storage.objects;

-- Deliberately NOT dropped:
--   "Avatars are publicly readable"        -- legacy photos must keep rendering
--   "managers upload facility photos"      -- operator surface, different risk class
--   "managers replace facility photos"
--   "managers delete facility photos"
--   "Managers read own facility photos"
