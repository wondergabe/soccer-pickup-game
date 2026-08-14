-- Revoke host access granted by the superseded automatic backfill.
--
-- Only applications that were recorded as `qualified_backfill` and were never
-- subsequently reviewed by an operator are returned to pending. Keep the
-- activation audit rows as evidence of the historical automatic grant.

do $$
begin
    update public.profiles p
       set is_host = false
     where exists (
               select 1
                 from public.host_activation_audit audit
                 join public.host_applications application
                   on application.id = audit.application_id
                where audit.user_id = p.id
                  and audit.activation_source = 'qualified_backfill'
                  and application.reviewed_by is null
                  and application.reviewed_at is null
           )
       and not exists (
               select 1
                 from public.host_applications manual_approval
                where manual_approval.user_id = p.id
                  and manual_approval.status = 'approved'
                  and manual_approval.reviewed_by is not null
           );

    update public.host_applications application
       set status = 'pending',
           reviewed_at = null,
           reviewed_by = null,
           review_note = 'Returned to review after automatic host approval was disabled.'
     where application.status = 'approved'
       and application.reviewed_by is null
       and application.reviewed_at is null
       and exists (
               select 1
                 from public.host_activation_audit audit
                where audit.application_id = application.id
                  and audit.activation_source = 'qualified_backfill'
           );
end;
$$;
