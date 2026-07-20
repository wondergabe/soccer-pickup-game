-- Facility-manager write access via RLS.
--
-- Lets a manager (a facility_managers row for auth.uid()) edit the facility they
-- manage and its child rows; admins keep full access. Everything here is ADDITIVE:
-- new permissive policies with fresh names. It does NOT touch the reservations or
-- payments policies from the payments migration, and does NOT alter any existing
-- SELECT (player-facing read) policy — permissive policies only widen access.
--
-- RLS is enabled idempotently below; per CLAUDE.md every table is already
-- "protected by RLS" with read policies in place, so these are no-ops that just
-- guarantee the write policies take effect. They never remove a read path.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 0. Boolean guard helpers (non-raising; usable inside policy expressions) -

-- SECURITY DEFINER so a policy can read facility_managers / profiles without
-- tripping those tables' own RLS (and to avoid policy recursion).
create or replace function public.can_manage_facility(p_facility_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1 from public.facility_managers fm
        where fm.facility_id = p_facility_id and fm.user_id = auth.uid()
    ) or exists (
        select 1 from public.profiles pr
        where pr.id = auth.uid() and pr.is_admin is true
    );
$$;

-- Resolve a field's facility, then reuse the check above.
create or replace function public.can_manage_field(p_field_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select public.can_manage_facility(
        (select facility_id from public.fields where id = p_field_id)
    );
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
    select exists (
        select 1 from public.profiles pr
        where pr.id = auth.uid() and pr.is_admin is true
    );
$$;

-- Ensure RLS is on (no-op if already enabled). Existing SELECT policies remain.
alter table public.facilities         enable row level security;
alter table public.fields             enable row level security;
alter table public.availability_rules enable row level security;
alter table public.field_blackouts    enable row level security;
alter table public.slots              enable row level security;

-- 1. facilities — managers UPDATE, admins ALL --------------------------------

drop policy if exists "managers update own facilities" on public.facilities;
create policy "managers update own facilities"
    on public.facilities for update to authenticated
    using (public.can_manage_facility(id))
    with check (public.can_manage_facility(id));

drop policy if exists "admins manage facilities" on public.facilities;
create policy "admins manage facilities"
    on public.facilities for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- 2. fields — managers UPDATE, admins ALL ------------------------------------

drop policy if exists "managers update own fields" on public.fields;
create policy "managers update own fields"
    on public.fields for update to authenticated
    using (public.can_manage_facility(facility_id))
    with check (public.can_manage_facility(facility_id));

drop policy if exists "admins manage fields" on public.fields;
create policy "admins manage fields"
    on public.fields for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- 3. availability_rules — managers INSERT/UPDATE/DELETE, admins ALL ----------

drop policy if exists "managers insert own rules" on public.availability_rules;
create policy "managers insert own rules"
    on public.availability_rules for insert to authenticated
    with check (public.can_manage_field(field_id));

drop policy if exists "managers update own rules" on public.availability_rules;
create policy "managers update own rules"
    on public.availability_rules for update to authenticated
    using (public.can_manage_field(field_id))
    with check (public.can_manage_field(field_id));

drop policy if exists "managers delete own rules" on public.availability_rules;
create policy "managers delete own rules"
    on public.availability_rules for delete to authenticated
    using (public.can_manage_field(field_id));

drop policy if exists "admins manage rules" on public.availability_rules;
create policy "admins manage rules"
    on public.availability_rules for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- 4. field_blackouts — managers INSERT/UPDATE/DELETE, admins ALL -------------

drop policy if exists "managers insert own blackouts" on public.field_blackouts;
create policy "managers insert own blackouts"
    on public.field_blackouts for insert to authenticated
    with check (public.can_manage_field(field_id));

drop policy if exists "managers update own blackouts" on public.field_blackouts;
create policy "managers update own blackouts"
    on public.field_blackouts for update to authenticated
    using (public.can_manage_field(field_id))
    with check (public.can_manage_field(field_id));

drop policy if exists "managers delete own blackouts" on public.field_blackouts;
create policy "managers delete own blackouts"
    on public.field_blackouts for delete to authenticated
    using (public.can_manage_field(field_id));

drop policy if exists "admins manage blackouts" on public.field_blackouts;
create policy "admins manage blackouts"
    on public.field_blackouts for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());

-- 5. slots — managers UPDATE only while open + unreserved, admins ALL --------

drop policy if exists "managers update open unreserved slots" on public.slots;
create policy "managers update open unreserved slots"
    on public.slots for update to authenticated
    using (
        public.can_manage_facility(facility_id)
        and status = 'open'
        and not exists (
            select 1
            from public.reservations r
            join public.matches m on m.id = r.match_id
            where m.slot_id = slots.id
        )
    )
    with check (
        public.can_manage_facility(facility_id)
    );

drop policy if exists "admins manage slots" on public.slots;
create policy "admins manage slots"
    on public.slots for all to authenticated
    using (public.is_admin())
    with check (public.is_admin());
