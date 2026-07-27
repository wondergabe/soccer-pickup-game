-- ─────────────────────────────────────────────────────────────────────────────
-- rls_security.test.sql — access-control regression tests (pgTAP)
--
-- Locks in the security invariants verified in SECURITY-AUDIT.md so a future
-- change (or an AI edit to a policy/RPC) can't silently reopen them.
--
-- HOW TO RUN (from the repo root, needs Docker):
--     supabase start          # boots a local Postgres with all migrations applied
--     supabase test db        # runs every *.test.sql under supabase/tests/
--
-- Everything runs inside ONE transaction that is ROLLED BACK at the end, so it
-- never persists data, needs no real accounts, and touches no secrets. Users are
-- impersonated exactly as PostgREST does for a signed-in request: switch to the
-- `authenticated` role and set the JWT `sub` claim (auth.uid() reads it).
--
-- Invariants covered:
--   1–2  match_is_free() classifies free vs paid correctly
--   3    a player CANNOT directly insert a FREE-game reservation
--   4    a player CANNOT directly insert a PAID-game reservation
--   5    a player CANNOT RSVP on another player's behalf
--   6    a player CANNOT read another player's payments
--   7    a player CANNOT edit another player's profile
--   8    a non-admin CANNOT call admin_set_host
--   9    a non-operator player CANNOT create a facility (operator-gated)
--   10   trigger/internal functions are not client-callable (regression guard)
-- ─────────────────────────────────────────────────────────────────────────────

begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

-- ── Fixtures (seeded as the test-runner superuser, before any impersonation) ──
-- Stable UUIDs so the assertions can reference them.
--   Alice = 1111…  (plain player)      Bob = 2222…  (host of both matches)
insert into auth.users (id, email) values
    ('11111111-1111-1111-1111-111111111111', 'alice@test.dev'),
    ('22222222-2222-2222-2222-222222222222', 'bob@test.dev');

-- handle_new_user() creates both profile rows, just as it does for real
-- signups. Set the fixture-specific names and roles on those rows.
update public.profiles
set display_name = 'Alice', is_host = false, is_admin = false
where id = '11111111-1111-1111-1111-111111111111';

update public.profiles
set display_name = 'Bob', is_host = true, is_admin = false
where id = '22222222-2222-2222-2222-222222222222';

insert into public.facilities (id, name) values
    ('aaaaaaaa-0000-0000-0000-000000000001', 'Test Arena');

insert into public.fields (id, facility_id, name, size, surface, default_price) values
    ('bbbbbbbb-0000-0000-0000-000000000001',
     'aaaaaaaa-0000-0000-0000-000000000001',
     'Test Field', '5v5', 'turf', 0);

-- One FREE slot (base_price 0) and one PAID slot (base_price 50).
insert into public.slots (
    id, facility_id, field_id, start_time, end_time, field_size, base_price, status
) values
    ('55550000-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001',
     'bbbbbbbb-0000-0000-0000-000000000001',
     now() + interval '2 days', now() + interval '2 days 1 hour', '5v5', 0,  'open'),
    ('55550000-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001',
     'bbbbbbbb-0000-0000-0000-000000000001',
     now() + interval '3 days', now() + interval '3 days 1 hour', '5v5', 50, 'open');

-- Free games are explicit promotions in the current pricing model. Configure
-- the free slot with a zero-cost booking allocation and immutable $0 plan so
-- the fixture follows the same publication path as production.
insert into public.field_booking_blocks (
    id, facility_id, physical_field_id, start_time, end_time,
    wholesale_cents, max_partitions, status, source, created_by
) values (
    'cccccccc-0000-0000-0000-000000000001',
    'aaaaaaaa-0000-0000-0000-000000000001',
    'bbbbbbbb-0000-0000-0000-000000000001',
    now() + interval '2 days', now() + interval '2 days 1 hour',
    0, 1, 'confirmed', 'manual',
    '22222222-2222-2222-2222-222222222222'
);

insert into public.slot_booking_allocations (
    slot_id, booking_block_id, partition_label, allocated_cost_cents,
    allocation_method, created_by
) values (
    '55550000-0000-0000-0000-000000000001',
    'cccccccc-0000-0000-0000-000000000001',
    'full-field', 0, 'equal',
    '22222222-2222-2222-2222-222222222222'
);

insert into public.slot_pricing_plans (
    slot_id, proposed_price_cents, promotion_label,
    complimentary_spots, configured_by
) values (
    '55550000-0000-0000-0000-000000000001',
    0, 'security-test-free-game', 1,
    '22222222-2222-2222-2222-222222222222'
);

insert into public.matches (id, slot_id, host_id, skill_level, gender_mix, player_cap, min_players, status) values
    ('66660000-0000-0000-0000-000000000001', '55550000-0000-0000-0000-000000000001',
     '22222222-2222-2222-2222-222222222222', 'all', 'mixed', 10, 2, 'open'),   -- FREE  match
    ('66660000-0000-0000-0000-000000000002', '55550000-0000-0000-0000-000000000002',
     '22222222-2222-2222-2222-222222222222', 'all', 'mixed', 10, 2, 'open');   -- PAID  match

-- Bob has a payment on the paid match; Alice must not be able to read it.
insert into public.payments (
    id, match_id, player_id, amount_cents, status,
    pricing_snapshot_id, pricing_version
)
select
    '77770000-0000-0000-0000-000000000001',
    m.id,
    '22222222-2222-2222-2222-222222222222',
    m.price_per_player,
    'succeeded',
    m.pricing_snapshot_id,
    m.pricing_version
from public.matches m
where m.id = '66660000-0000-0000-0000-000000000002';

-- ── Become Alice (a signed-in, non-admin player) ─────────────────────────────
set local role authenticated;
set local request.jwt.claims to '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}';

-- 1–2 · match_is_free classification
select ok(     public.match_is_free('66660000-0000-0000-0000-000000000001'),
    'match_is_free() is TRUE for a base_price=0 game');
select ok( not public.match_is_free('66660000-0000-0000-0000-000000000002'),
    'match_is_free() is FALSE for a paid game');

-- 3 · All joins use the server-owned join flow; direct FREE-game writes fail.
select throws_ok(
    $$ insert into public.reservations (match_id, player_id)
       values ('66660000-0000-0000-0000-000000000001','11111111-1111-1111-1111-111111111111') $$,
    '42501',
    null,
    'player CANNOT directly insert a free-game reservation');

-- 4 · Paid joins must also use the server-owned payment flow.
select throws_ok(
    $$ insert into public.reservations (match_id, player_id)
       values ('66660000-0000-0000-0000-000000000002','11111111-1111-1111-1111-111111111111') $$,
    '42501',
    null,
    'player CANNOT directly insert a paid-game reservation');

-- 5 · Alice CANNOT RSVP on Bob's behalf (even for a free game)
select throws_ok(
    $$ insert into public.reservations (match_id, player_id)
       values ('66660000-0000-0000-0000-000000000001','22222222-2222-2222-2222-222222222222') $$,
    '42501',
    null,
    'player CANNOT RSVP on another player''s behalf');

-- 6 · Alice CANNOT read Bob's payments (RLS filters to own rows)
select is(
    (select count(*)::int from public.payments
     where player_id = '22222222-2222-2222-2222-222222222222'),
    0,
    'player cannot read another player''s payment ledger');

-- 7 · Alice CANNOT edit Bob's profile (UPDATE affects 0 rows under RLS)
select is_empty(
    $$ update public.profiles set display_name = 'hacked'
       where id = '22222222-2222-2222-2222-222222222222'
       returning 1 $$,
    'player cannot edit another player''s profile');

-- 8 · Alice (non-admin) CANNOT grant host via the admin RPC (internal guard raises)
select throws_ok(
    $$ select public.admin_set_host('bob@test.dev', true) $$,
    'P0001',
    null,
    'non-admin cannot call admin_set_host');

-- 9 · Alice (a plain player, not a facility account) CANNOT create a facility.
--     The deployed operator gate prevents a player from self-promoting into a
--     facility manager.
select throws_ok(
    $$ select public.create_facility_full(
         '{"name":"Sneaky FC","address":"1 Main St","latitude":40.0,"longitude":-105.0,
           "fields":[{"size":"5v5","surface":"turf","default_price":50}]}'::jsonb) $$,
    '42501',
    null,
    'a non-operator player cannot create a facility (operator-gated)');

-- ── Grant-surface guard (no execution) ───────────────────────────────────────
reset role;
-- 10 · Trigger/internal functions must never be reachable via PostgREST RPC.
--     These are already restricted to postgres/service_role — this test locks
--     that in so a future migration can't silently re-widen the grant.
select is(
    has_function_privilege('authenticated', 'public.promote_from_waitlist()', 'EXECUTE')
      or has_function_privilege('anon', 'public.promote_from_waitlist()', 'EXECUTE'),
    false,
    'trigger function promote_from_waitlist is not client-callable');

select * from finish();
rollback;
