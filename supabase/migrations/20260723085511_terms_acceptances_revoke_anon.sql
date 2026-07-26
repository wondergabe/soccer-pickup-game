-- Take EXECUTE on record_terms_acceptance away from `anon`.
--
-- The previous migration did `revoke all ... from public`, which is not enough:
-- Supabase's default privileges hand `anon` its own direct grant on new functions
-- in `public`, and revoking from PUBLIC never touches a role-specific grant. So a
-- signed-out caller could still invoke the RPC — where `auth.uid()` is null and it
-- raises 28000, but only after entering a SECURITY DEFINER body. Revoke it at the
-- door instead.
--
-- The re-grant to `authenticated` is a no-op restatement, kept so the intended end
-- state is readable in one file.
--
-- Applied to prod 2026-07-23 as `20260723085511_terms_acceptances_revoke_anon`;
-- this file is the after-the-fact recording of it.

revoke all on function public.record_terms_acceptance(text, text, text) from anon;
grant execute on function public.record_terms_acceptance(text, text, text) to authenticated;
