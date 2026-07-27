-- Owner-controlled facility-manager approvals.
--
-- The authenticated app administrator can review every current assignment and
-- approve a registered user by email for one explicit facility. There is no
-- client-side or self-approval path. Every approval is recorded for audit.

create table if not exists public.facility_manager_approval_audit (
    id uuid primary key default gen_random_uuid(),
    facility_id uuid not null references public.facilities(id) on delete cascade,
    -- UUIDs are retained as audit identifiers without foreign keys so a user's
    -- self-service account deletion cannot be blocked by an approval record.
    target_user_id uuid not null,
    approved_by uuid not null,
    role text not null check (role in ('manager', 'host')),
    created_at timestamptz not null default now()
);

create index if not exists facility_manager_approval_audit_facility_idx
    on public.facility_manager_approval_audit(facility_id, created_at desc);

alter table public.facility_manager_approval_audit enable row level security;

drop policy if exists "admins read facility manager approval audit"
    on public.facility_manager_approval_audit;
create policy "admins read facility manager approval audit"
    on public.facility_manager_approval_audit
    for select
    to authenticated
    using (public.is_admin());

revoke insert, update, delete on public.facility_manager_approval_audit
    from anon, authenticated;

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
    v_admin uuid := auth.uid();
    v_target uuid;
    v_email text := lower(nullif(btrim(p_email), ''));
begin
    if v_admin is null or not public.is_admin() then
        raise exception 'Not authorized'
            using errcode = '42501';
    end if;
    if p_role not in ('manager', 'host') then
        raise exception 'Invalid role: %', p_role;
    end if;
    if v_email is null then
        raise exception 'Email is required';
    end if;
    if not exists (
        select 1 from public.facilities where id = p_facility_id
    ) then
        raise exception 'Facility not found';
    end if;

    select id
      into v_target
      from auth.users
     where lower(email) = v_email;
    if v_target is null then
        raise exception 'No registered user with that email';
    end if;

    insert into public.facility_managers (facility_id, user_id, role)
    values (p_facility_id, v_target, p_role)
    on conflict (facility_id, user_id)
    do update set role = excluded.role;

    insert into public.facility_manager_approval_audit (
        facility_id, target_user_id, approved_by, role
    )
    values (p_facility_id, v_target, v_admin, p_role);
end;
$$;

revoke all on function public.admin_add_manager(text, uuid, text)
    from public, anon;
grant execute on function public.admin_add_manager(text, uuid, text)
    to authenticated;

create or replace function public.admin_list_facility_managers()
returns table (
    facility_id uuid,
    facility_name text,
    user_id uuid,
    email text,
    display_name text,
    role text
)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
    if auth.uid() is null or not public.is_admin() then
        raise exception 'Not authorized'
            using errcode = '42501';
    end if;

    return query
    select
        fm.facility_id,
        f.name,
        fm.user_id,
        u.email::text,
        p.display_name,
        fm.role
    from public.facility_managers fm
    join public.facilities f on f.id = fm.facility_id
    join auth.users u on u.id = fm.user_id
    left join public.profiles p on p.id = fm.user_id
    where fm.role = 'manager'
    order by f.name, coalesce(p.display_name, u.email::text);
end;
$$;

revoke all on function public.admin_list_facility_managers()
    from public, anon;
grant execute on function public.admin_list_facility_managers()
    to authenticated;
