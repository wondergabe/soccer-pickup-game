-- Security fix: prevent privilege-column self-escalation on public.profiles.
--
-- Before: table-level INSERT/UPDATE was granted to anon+authenticated on ALL
-- columns, and the RLS UPDATE policy checks only the row (auth.uid() = id), not
-- which columns change. Any authenticated user could PATCH their own row to set
-- is_admin = true (or is_host = true) and take over the whole admin surface.
--
-- After: only the player-editable columns are writable by clients. The privilege
-- and system columns (is_admin, is_host, host_rating, host_rating_count,
-- hosted_games_count, id, created_at) change only through SECURITY DEFINER admin
-- RPCs and DB triggers. is_admin/is_host are NOT NULL DEFAULT false, so client
-- inserts that omit them fall back to the safe default.

revoke insert, update on public.profiles from anon, authenticated;

grant update (display_name, skill_level, preferred_position, avatar_url)
  on public.profiles to authenticated;

grant insert (id, display_name, skill_level, preferred_position, avatar_url)
  on public.profiles to authenticated;
