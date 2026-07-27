-- Run after `supabase db push` as a database owner/service role.
-- Structural checks only; the authenticated multi-user IDOR checks remain in
-- support-incident-runbook.md because they require real JWT sessions.

do $$
declare
    v_table text;
begin
    foreach v_table in array array[
        'support_staff_roles',
        'support_settings',
        'support_cases',
        'case_events',
        'case_attachments',
        'incident_records',
        'support_escalation_outbox',
        'support_remedy_requests'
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

    if has_function_privilege(
        'anon',
        'public.create_support_case(uuid,text,text,text,boolean,timestamptz,boolean,uuid,uuid,uuid,text,text,text)',
        'EXECUTE'
    ) then
        raise exception 'anon can execute create_support_case';
    end if;

    if not has_function_privilege(
        'authenticated',
        'public.create_support_case(uuid,text,text,text,boolean,timestamptz,boolean,uuid,uuid,uuid,text,text,text)',
        'EXECUTE'
    ) then
        raise exception 'authenticated cannot execute create_support_case';
    end if;

    if not exists (
        select 1
          from pg_trigger
         where tgname = 'case_events_append_only'
           and not tgisinternal
    ) then
        raise exception 'Append-only case event trigger is missing';
    end if;

    if not exists (
        select 1
          from storage.buckets
         where id = 'case-attachments'
           and public is false
           and file_size_limit = 10485760
    ) then
        raise exception 'Private attachment bucket configuration is missing';
    end if;

    if not exists (
        select 1
          from pg_constraint
         where conname = 'push_notification_outbox_event_type_check'
           and pg_get_constraintdef(oid) like '%support_case_updated%'
           and pg_get_constraintdef(oid) like '%safety_report_update%'
    ) then
        raise exception 'Support/safety push compatibility constraint is missing';
    end if;
end;
$$;

select
    'support schema structural checks passed' as result,
    (select count(*) from public.support_cases) as case_count,
    (select count(*) from public.support_escalation_outbox
      where status in ('pending', 'failed')) as pending_safety_handoffs,
    (select count(*) from public.support_remedy_requests
      where status in ('requested', 'failed')) as pending_remedies;
