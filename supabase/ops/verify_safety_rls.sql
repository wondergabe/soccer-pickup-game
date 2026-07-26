-- Run after `supabase db push` as a database owner/service role.
-- These are structural checks. Complete the four-account IDOR scenarios in
-- safety-moderation-runbook.md with real reporter, subject, moderator, and
-- unrelated-user JWTs before launch.

do $$
declare
    v_table text;
begin
    foreach v_table in array array[
        'safety_reports',
        'user_blocks',
        'moderation_actions',
        'moderation_action_idempotency',
        'moderation_appeals',
        'moderation_audit_events',
        'moderation_evidence',
        'safety_booking_reviews',
        'safety_analytics_events'
    ]
    loop
        if not exists (
            select 1
              from pg_class c
              join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'public'
               and c.relname = v_table
               and c.relrowsecurity is true
        ) then
            raise exception 'RLS is not enabled on public.%', v_table;
        end if;

        if has_table_privilege('anon', format('public.%I', v_table), 'SELECT')
           or has_table_privilege('authenticated', format('public.%I', v_table), 'SELECT')
           or has_table_privilege('authenticated', format('public.%I', v_table), 'INSERT')
           or has_table_privilege('authenticated', format('public.%I', v_table), 'UPDATE')
           or has_table_privilege('authenticated', format('public.%I', v_table), 'DELETE') then
            raise exception 'Unexpected client table privilege on public.%', v_table;
        end if;
    end loop;

    if not has_function_privilege(
        'authenticated',
        'public.submit_safety_report(uuid,text,uuid,uuid,text,text,boolean,timestamp with time zone,boolean,text)',
        'EXECUTE'
    ) then
        raise exception 'Authenticated users cannot submit safety reports';
    end if;

    if has_function_privilege(
        'anon',
        'public.submit_safety_report(uuid,text,uuid,uuid,text,text,boolean,timestamp with time zone,boolean,text)',
        'EXECUTE'
    ) then
        raise exception 'Anonymous users can submit safety reports';
    end if;

    if has_function_privilege(
        'authenticated',
        'public.users_may_interact(uuid,uuid)',
        'EXECUTE'
    ) or has_function_privilege(
        'authenticated',
        'public.may_view_safety_profile(uuid,uuid)',
        'EXECUTE'
    ) or has_function_privilege(
        'authenticated',
        'public.has_active_moderation_scope(uuid,text)',
        'EXECUTE'
    ) then
        raise exception 'A private safety authorization helper is client-callable';
    end if;

    if not has_function_privilege(
        'authenticated',
        'public.apply_moderation_action_idempotent(uuid,uuid,text,text,text,text,text,boolean,timestamp with time zone,timestamp with time zone)',
        'EXECUTE'
    ) or has_function_privilege(
        'authenticated',
        'public.apply_moderation_action(uuid,text,text,text,text,text,boolean,timestamp with time zone,timestamp with time zone)',
        'EXECUTE'
    ) then
        raise exception 'Moderator actions do not enforce the idempotent wrapper';
    end if;

    if not has_function_privilege(
        'authenticated',
        'public.reverse_moderation_action_idempotent(uuid,text)',
        'EXECUTE'
    ) or has_function_privilege(
        'authenticated',
        'public.reverse_moderation_action(uuid,text)',
        'EXECUTE'
    ) then
        raise exception 'Moderator reversals do not enforce the idempotent wrapper';
    end if;

    if not exists (
        select 1
          from pg_policy p
          join pg_class c on c.oid = p.polrelid
          join pg_namespace n on n.oid = c.relnamespace
         where n.nspname = 'public'
           and c.relname = 'profiles'
           and p.polname = 'safety_profile_block_boundaries'
           and p.polpermissive is false
    ) then
        raise exception 'Restrictive blocked-profile policy is missing';
    end if;

    if not exists (
        select 1 from pg_trigger
         where tgname = 'moderation_audit_append_only'
           and not tgisinternal
    ) then
        raise exception 'Append-only moderation audit trigger is missing';
    end if;

    if not exists (
        select 1 from pg_trigger
         where tgname = 'reservations_safety_eligibility'
           and not tgisinternal
    ) or not exists (
        select 1 from pg_trigger
         where tgname = 'matches_safety_host_eligibility'
           and not tgisinternal
    ) then
        raise exception 'Server capability-enforcement trigger is missing';
    end if;

    if not exists (
        select 1
          from pg_constraint
         where conname = 'push_notification_outbox_event_type_check'
           and pg_get_constraintdef(oid) like '%support_case_updated%'
           and pg_get_constraintdef(oid) like '%safety_report_update%'
           and pg_get_constraintdef(oid) like '%safety_account_update%'
    ) then
        raise exception 'Neutral support/safety notification classes are missing';
    end if;

    if not exists (
        select 1
          from storage.buckets
         where id = 'case-attachments'
           and public is false
           and file_size_limit = 10485760
    ) then
        raise exception 'Private evidence bucket configuration is missing';
    end if;
end;
$$;

select
    'safety RLS structural checks passed' as result,
    (select count(*) from public.safety_reports
      where status not in ('closed', 'no_action')) as open_reports,
    (select count(*) from public.moderation_actions
      where status = 'active'
        and (ends_at is null or ends_at > now())) as active_actions,
    (select count(*) from public.safety_booking_reviews
      where status <> 'resolved') as pending_booking_reviews;
