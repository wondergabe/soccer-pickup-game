-- Immediate, self-service account deletion support.
--
-- The old design only created a pending-review row. There is no review queue:
-- the authenticated delete-account Edge Function resolves future bookings,
-- calls this service-role-only cleanup transaction, disables the Auth identity,
-- and returns success so the app can sign out.

drop function if exists public.request_account_deletion();
drop table if exists public.account_deletion_requests cascade;

create or replace function public.prepare_account_deletion(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.role() <> 'service_role' then
        raise exception 'Service role required' using errcode = '42501';
    end if;
    if p_user_id is null then
        raise exception 'User id is required';
    end if;

    -- Stop future generation before the profile is anonymized. Already-created
    -- games are cancelled and refunded by the Edge Function first.
    update public.residencies
       set status = 'ended',
           ended_at = coalesce(ended_at, now()),
           updated_at = now()
     where host_id = p_user_id
       and status <> 'ended';

    -- Remove player-controlled and access-grant data.
    delete from public.reservations where player_id = p_user_id;
    delete from public.favorite_facilities where user_id = p_user_id;
    delete from public.game_stats where player_id = p_user_id;
    delete from public.host_ratings
     where rater_id = p_user_id or host_id = p_user_id;
    delete from public.host_applications where user_id = p_user_id;
    delete from public.facility_managers where user_id = p_user_id;
    delete from public.portal_operators where user_id = p_user_id;
    delete from public.cms_operators where user_id = p_user_id;
    delete from public.support_staff_roles where user_id = p_user_id;
    delete from public.user_blocks
     where blocker_id = p_user_id or blocked_id = p_user_id;
    delete from public.push_devices where user_id = p_user_id;
    delete from public.push_notification_outbox where recipient_user_id = p_user_id;
    delete from public.terms_acceptances where user_id = p_user_id;

    -- Retained support/safety records lose their direct account link. Narratives
    -- may remain when needed for an incident, legal hold, or enforcement record.
    update public.support_cases
       set requester_id = null,
           requester_reference = null
     where requester_id = p_user_id;
    update public.case_events set actor_id = null where actor_id = p_user_id;
    update public.case_attachments set uploader_id = null where uploader_id = p_user_id;
    update public.incident_records set owner_id = null where owner_id = p_user_id;
    update public.safety_reports
       set reporter_id = null,
           reporter_reference = null,
           subject_user_id = case
               when subject_user_id = p_user_id then null
               else subject_user_id
           end,
           assigned_moderator_id = case
               when assigned_moderator_id = p_user_id then null
               else assigned_moderator_id
           end
     where reporter_id = p_user_id
        or subject_user_id = p_user_id
        or assigned_moderator_id = p_user_id;
    update public.moderation_appeals
       set appellant_id = case when appellant_id = p_user_id then null else appellant_id end,
           appellant_reference = case
               when appellant_id = p_user_id then null
               else appellant_reference
           end,
           reviewer_id = case when reviewer_id = p_user_id then null else reviewer_id end
     where appellant_id = p_user_id or reviewer_id = p_user_id;
    update public.moderation_audit_events
       set actor_id = null
     where actor_id = p_user_id;
    update public.safety_booking_reviews
       set assigned_to = null
     where assigned_to = p_user_id;

    -- Retain transaction and immutable audit records under a pseudonymous UUID,
    -- but remove every profile field that can identify or privilege the user.
    update public.reconciliation_log
       set resolved_by = null
     where resolved_by = p_user_id;
    update public.pricing_policies
       set approved_by = null
     where approved_by = p_user_id;
    update public.field_booking_blocks
       set created_by = null
     where created_by = p_user_id;
    update public.slot_booking_allocations
       set created_by = null
     where created_by = p_user_id;
    update public.complimentary_spots
       set approved_by = null
     where approved_by = p_user_id;
    update public.pricing_events
       set actor_id = null
     where actor_id = p_user_id;

    update public.profiles
       set display_name = 'Deleted player',
           preferred_position = null,
           avatar_url = null,
           avatar_preset = null,
           skill_level = null,
           bio = null,
           prefs = '{}'::jsonb,
           onboarding_completed = false,
           is_host = false,
           is_admin = false,
           host_rating = null,
           host_rating_count = 0,
           hosted_games_count = 0,
           games_played = 0
     where id = p_user_id;
end;
$$;

revoke all on function public.prepare_account_deletion(uuid)
    from public, anon, authenticated;
grant execute on function public.prepare_account_deletion(uuid)
    to service_role;
