-- Defense-in-depth: stop exposing internal SECURITY DEFINER functions as public
-- REST RPC endpoints. The admin_* functions already fail closed via is_admin(),
-- but trigger functions and login-required RPCs should not be anon-callable.
--
-- Tier A — trigger / event-trigger functions: no client ever calls these directly.
-- Triggers fire under the table owner, so revoking client EXECUTE does not affect
-- trigger firing. Revoke from everyone except owner/service_role.
revoke execute on function public.assign_reservation_status() from public, anon, authenticated;
revoke execute on function public.handle_new_user()            from public, anon, authenticated;
revoke execute on function public.promote_from_waitlist()      from public, anon, authenticated;
revoke execute on function public.sync_host_rating()           from public, anon, authenticated;
revoke execute on function public.sync_match_fullness()        from public, anon, authenticated;
revoke execute on function public.rls_auto_enable()            from public, anon, authenticated;

-- Tier B — SECURITY DEFINER RPCs that require a logged-in user. Drop PUBLIC + anon
-- (an anonymous caller has no auth.uid()/is_admin and would only ever be rejected),
-- keep `authenticated` so the web app and iOS client keep working.
-- NOTE: submit_venue_lead is intentionally left anon-executable — the public
-- marketing "list your venue" form calls it as anon.
revoke execute on function public.admin_add_manager(text, uuid, text)        from public, anon;
revoke execute on function public.admin_set_host(text, boolean)              from public, anon;
revoke execute on function public.admin_create_facility(text, text, text)    from public, anon;
revoke execute on function public.admin_review_host_application(uuid, boolean) from public, anon;
revoke execute on function public.host_match(uuid, text, text, integer, integer, text) from public, anon;
revoke execute on function public.create_facility_full(jsonb)                from public, anon;
revoke execute on function public.publish_facility(uuid)                     from public, anon;
revoke execute on function public.update_slot_price(uuid, numeric)           from public, anon;
revoke execute on function public.facility_dashboard(uuid)                   from public, anon;
revoke execute on function public.facility_earnings_summary(uuid, text)      from public, anon;
revoke execute on function public.facility_utilization(uuid, integer)        from public, anon;
revoke execute on function public.list_managed_facilities()                  from public, anon;
revoke execute on function public.generate_slots(integer)                    from public, anon;
revoke execute on function public.regenerate_slots(uuid)                     from public, anon;
revoke execute on function public.recompute_hosted_games()                   from public, anon;
revoke execute on function public.assert_can_manage_facility(uuid)           from public, anon;
