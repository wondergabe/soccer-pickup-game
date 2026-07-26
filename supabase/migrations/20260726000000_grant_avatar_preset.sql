-- Grant client access to profiles.avatar_preset.
--
-- `20260720200419_restrict_profiles_privilege_columns` revoked table-level
-- INSERT/UPDATE on profiles and re-granted them column-by-column, so a column
-- added afterwards is invisible and unwritable to clients until it is named here.
-- `20260723000000_preset_avatars` adds avatar_preset but grants nothing on it, and
-- ProfileService both selects it (fetchPlayers) and writes it in every
-- updateProfile payload — so without this, saving a profile fails with 42501
-- regardless of whether the player touched their avatar.
--
-- SELECT goes to anon as well, matching every other profile column: the games feed
-- and public match pages render rosters without a session.
--
-- The privilege columns (is_admin, is_host, host_rating, …) stay ungranted. This
-- adds exactly one player-editable column and does not widen that surface.

grant select (avatar_preset) on public.profiles to anon, authenticated;
grant insert (avatar_preset) on public.profiles to authenticated;
grant update (avatar_preset) on public.profiles to authenticated;
