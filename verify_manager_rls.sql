-- Verification for the facility-manager RLS policies
-- (migration 20260715040000_facility_manager_rls.sql).
--
-- HOW TO USE
--   1. Fill in the five \set placeholders below (psql), OR find/replace the
--      :'name' tokens if pasting into the Supabase SQL editor (which has no \set —
--      see the "SQL editor" note under each block).
--   2. Run top to bottom. Every behavioral check is wrapped in begin;/rollback;
--      so NOTHING persists — safe to re-run.
--
-- Get the ids you need:
--   select id, name from public.facilities order by name;                    -- facilities
--   select fm.user_id, f.name from public.facility_managers fm                -- a manager + their facility
--     join public.facilities f on f.id = fm.facility_id;
--   select f.id, f.facility_id from public.fields f;                         -- fields
--   select s.id from public.slots s where s.status <> 'open' limit 1;        -- a claimed/non-open slot
--   select id from public.profiles where is_admin;                           -- an admin user
--
-- Expected-result legend:
--   UPDATE/DELETE returning "0 rows" (NOT an error) = RLS silently filtered a row
--   you may not touch — that is the intended "deny" outcome.

-- psql variables (ignored by the Supabase SQL editor — replace :'tokens' by hand there):
\set MANAGER_UID   '00000000-0000-0000-0000-000000000000'
\set ADMIN_UID     '00000000-0000-0000-0000-000000000000'
\set MANAGED_FAC   '00000000-0000-0000-0000-000000000000'
\set UNMANAGED_FAC '00000000-0000-0000-0000-000000000000'
\set MANAGED_FIELD '00000000-0000-0000-0000-000000000000'
\set CLAIMED_SLOT  '00000000-0000-0000-0000-000000000000'

-- =========================================================================
-- A. Structural check: all 14 new policies exist (expect 14 rows)
-- =========================================================================
select tablename, cmd, policyname
from pg_policies
where schemaname = 'public'
  and policyname in (
    'managers update own facilities','admins manage facilities',
    'managers update own fields','admins manage fields',
    'managers insert own rules','managers update own rules',
    'managers delete own rules','admins manage rules',
    'managers insert own blackouts','managers update own blackouts',
    'managers delete own blackouts','admins manage blackouts',
    'managers update open unreserved slots','admins manage slots'
  )
order by tablename, cmd, policyname;

-- =========================================================================
-- B. facilities — UPDATE allowed on managed, denied on unmanaged
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: UPDATE 1
  update public.facilities set contact_phone = '555-0100' where id = :'MANAGED_FAC';
  -- expect: UPDATE 0  (RLS filters the unmanaged facility)
  update public.facilities set contact_phone = '555-0100' where id = :'UNMANAGED_FAC';
rollback;
-- SQL editor: replace :'MANAGER_UID' / :'MANAGED_FAC' / :'UNMANAGED_FAC' with quoted literals.

-- =========================================================================
-- C. fields — managers UPDATE; managers may NOT insert (scope: UPDATE only)
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: UPDATE >= 1
  update public.fields set surface = 'turf' where facility_id = :'MANAGED_FAC';
rollback;

begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: ERROR "new row violates row-level security policy for table \"fields\""
  -- (managers were intentionally NOT granted INSERT on fields — creation goes via
  --  create_facility_full / admin). Comment out if you don't want the txn to abort.
  insert into public.fields (facility_id, name, size, surface, default_price)
  values (:'MANAGED_FAC', 'RLS probe', '5v5', 'turf', 100);
rollback;

-- =========================================================================
-- D. availability_rules — INSERT / UPDATE / DELETE on managed field
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: INSERT 0 1
  insert into public.availability_rules
    (field_id, weekday, start_minute, end_minute, slot_minutes, active)
  values (:'MANAGED_FIELD', 1, 1080, 1320, 90, true);
  -- expect: UPDATE >= 1
  update public.availability_rules set active = false where field_id = :'MANAGED_FIELD';
  -- expect: DELETE >= 1
  delete from public.availability_rules where field_id = :'MANAGED_FIELD';
rollback;

-- =========================================================================
-- E. field_blackouts — INSERT / UPDATE / DELETE on managed field
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: INSERT 0 1
  insert into public.field_blackouts (field_id, starts_at, ends_at, reason)
  values (:'MANAGED_FIELD', now(), now() + interval '1 hour', 'RLS probe');
  -- expect: UPDATE >= 1
  update public.field_blackouts set reason = 'RLS probe 2' where field_id = :'MANAGED_FIELD';
  -- expect: DELETE >= 1
  delete from public.field_blackouts where field_id = :'MANAGED_FIELD';
rollback;

-- =========================================================================
-- F. slots — UPDATE only when open + unreserved; denied on claimed/reserved
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'MANAGER_UID')::text, true);
  -- expect: UPDATE = (count of OPEN, unreserved slots at the facility)
  update public.slots set base_price = 120
  where facility_id = :'MANAGED_FAC' and status = 'open';
  -- expect: UPDATE 0  (claimed/non-open slot is filtered by the policy)
  update public.slots set base_price = 120 where id = :'CLAIMED_SLOT';
rollback;

-- =========================================================================
-- G. admin ALL — an admin can INSERT (full access on the child tables)
-- =========================================================================
begin;
  select set_config('request.jwt.claims', json_build_object('sub', :'ADMIN_UID')::text, true);
  -- expect: INSERT 0 1
  insert into public.fields (facility_id, name, size, surface, default_price)
  values (:'MANAGED_FAC', 'admin probe', '5v5', 'turf', 100);
rollback;

-- =========================================================================
-- H. Guardrail: confirm the payments-migration policies are UNCHANGED
--    (expect the reservations insert policy + the payments select policy)
-- =========================================================================
select tablename, policyname, cmd
from pg_policies
where schemaname = 'public'
  and tablename in ('reservations', 'payments')
order by tablename, policyname;
