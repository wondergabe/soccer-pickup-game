-- The app owner must never be locked out by auxiliary staff-role tables.
--
-- Explicit portal/CMS operator rows still support future delegation, but an app
-- administrator can always operate both surfaces without first granting
-- themselves a second role.

create or replace function public.is_portal_admin(uid uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
    select exists (
        select 1
          from public.profiles pr
         where pr.id = uid
           and pr.is_admin is true
    ) or exists (
        select 1
          from public.facility_managers fm
         where fm.user_id = uid
           and fm.role = 'manager'
    ) or exists (
        select 1
          from public.portal_operators po
         where po.user_id = uid
    );
$function$;

revoke all on function public.is_portal_admin(uuid) from public;
grant execute on function public.is_portal_admin(uuid)
    to anon, authenticated, service_role;

create or replace function public.is_cms_operator()
returns boolean
language sql
stable
security definer
set search_path to ''
as $function$
    select exists (
        select 1
          from public.profiles pr
         where pr.id = auth.uid()
           and pr.is_admin is true
    ) or exists (
        select 1
          from public.cms_operators co
         where co.user_id = auth.uid()
    );
$function$;

revoke all on function public.is_cms_operator() from public;
grant execute on function public.is_cms_operator()
    to anon, authenticated, service_role;
