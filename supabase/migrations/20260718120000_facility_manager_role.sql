-- Step 1 of the webapp migration plan: manager vs. host roles on facility_managers.
--
-- Goal: a `host` grant must NEVER confer manager rights (facility/field/slot/rule/
-- blackout writes). This is the "RLS rider" from the decision record.
--
-- Why this is enough: no RLS policy references facility_managers directly. The
-- facility-write policies from 20260715040000_facility_manager_rls.sql all route
-- through can_manage_facility() / can_manage_field(), and the SECURITY DEFINER RPCs
-- guard via assert_can_manage_facility(). So adding `role = 'manager'` to those
-- helpers propagates to every write path centrally. can_manage_field delegates to
-- can_manage_facility, so it inherits the filter automatically.
--
-- Backward compatibility: the column backfills existing rows to 'manager' via its
-- default, so the currently-shipped iOS app's operators keep full access. The
-- admin_add_manager RPC keeps working for the old app: p_role defaults to 'manager',
-- so the app's existing {p_email, p_facility_id} call still resolves.
--
-- !! DEPLOYMENT WARNING: the repo is 6 migrations AHEAD of production. Applied to
--    prod: 20260713000000 .. 20260715060000. NOT applied: 20260715070000
--    (payment_cancellation / cancel_match), 20260715080000 (reconciliation_log),
--    20260715090000 (app_settings), 20260715100000 (host_reputation),
--    20260716000000 (facility_utilization), 20260716010000 (residency_engine).
--    Running `supabase db push` will apply ALL SIX of those before this file.
--    Reconcile that drift deliberately before pushing — do not let this ride along.

-- 1. Role column. Backfills existing rows to 'manager' (backward-compatible).
alter table public.facility_managers
  add column if not exists role text not null default 'manager'
  check (role in ('manager', 'host'));

-- 2. Manager-check helpers now require role = 'manager'.

create or replace function public.can_manage_facility(p_facility_id uuid)
returns boolean
language sql
stable security definer
set search_path to 'public'
as $$
    select exists (
        select 1 from public.facility_managers fm
        where fm.facility_id = p_facility_id
          and fm.user_id = auth.uid()
          and fm.role = 'manager'
    ) or exists (
        select 1 from public.profiles pr
        where pr.id = auth.uid() and pr.is_admin is true
    );
$$;

create or replace function public.assert_can_manage_facility(p_facility_id uuid)
returns void
language plpgsql
stable security definer
set search_path to 'public'
as $$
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
    ) then
        raise exception 'Not authorized: you must manage this facility (or be an admin).';
    end if;
end;
$$;

create or replace function public.is_facility_manager(f_id uuid)
returns boolean
language sql
stable security definer
set search_path to ''
as $$
    select exists (
        select 1 from public.facility_managers m
        where m.facility_id = f_id
          and m.user_id = auth.uid()
          and m.role = 'manager'
    );
$$;

-- 3. admin_add_manager gains an optional role (defaults 'manager' for back-compat).
--    Drop the 2-arg form first: adding a parameter creates a new overload rather
--    than replacing, which would leave an ambiguous pair for PostgREST.
drop function if exists public.admin_add_manager(text, uuid);

create or replace function public.admin_add_manager(
    p_email text,
    p_facility_id uuid,
    p_role text default 'manager'
)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
    uid uuid;
begin
    if not public.is_admin() then
        raise exception 'Not authorized';
    end if;
    if p_role not in ('manager', 'host') then
        raise exception 'Invalid role: %', p_role;
    end if;
    select id into uid from auth.users where lower(email) = lower(p_email);
    if uid is null then
        raise exception 'No user with that email';
    end if;
    insert into public.facility_managers (facility_id, user_id, role)
    values (p_facility_id, uid, p_role)
    on conflict (facility_id, user_id) do update set role = excluded.role;
end;
$$;
