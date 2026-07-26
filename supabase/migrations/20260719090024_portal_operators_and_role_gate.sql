-- R3: portal role gate — operators + the single is_portal_admin() check, and extend
-- the central facility-authorization helpers so an operator manages every facility.

create table if not exists public.portal_operators (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.portal_operators enable row level security;

drop policy if exists "operators read own row" on public.portal_operators;
create policy "operators read own row" on public.portal_operators
  for select to authenticated using (user_id = auth.uid());

grant select on public.portal_operators to authenticated;
grant all on public.portal_operators to service_role;

-- The single portal gate: an active facility manager OR a portal operator.
create or replace function public.is_portal_admin(uid uuid default auth.uid())
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select exists (
    select 1 from public.facility_managers fm
    where fm.user_id = uid and fm.role = 'manager'
  ) or exists (
    select 1 from public.portal_operators po
    where po.user_id = uid
  );
$function$;

grant execute on function public.is_portal_admin(uuid) to anon, authenticated, service_role;

-- Operators manage every facility. Managers unchanged (own facilities only).
create or replace function public.can_manage_facility(p_facility_id uuid)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select exists (
    select 1 from public.facility_managers fm
    where fm.facility_id = p_facility_id
      and fm.user_id = auth.uid()
      and fm.role = 'manager'
  ) or exists (
    select 1 from public.profiles pr
    where pr.id = auth.uid() and pr.is_admin is true
  ) or exists (
    select 1 from public.portal_operators po
    where po.user_id = auth.uid()
  );
$function$;

create or replace function public.assert_can_manage_facility(p_facility_id uuid)
returns void
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
    v_uid uuid := auth.uid();
begin
    if v_uid is null then
        raise exception 'Not authenticated.';
    end if;

    if not exists (
        select 1 from public.facility_managers fm
        where fm.facility_id = p_facility_id
          and fm.user_id = v_uid
          and fm.role = 'manager'
    ) and not exists (
        select 1 from public.profiles pr
        where pr.id = v_uid and pr.is_admin is true
    ) and not exists (
        select 1 from public.portal_operators po
        where po.user_id = v_uid
    ) then
        raise exception 'Not authorized: you must manage this facility (or be an admin).';
    end if;
end;
$function$;
