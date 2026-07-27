-- Seed: one field + one upcoming hosted game per Front Range facility, so the
-- Nearby map and distance sort have live pins to tap.
--
-- PREREQUISITE: run seed_facilities.sql first (this matches facilities by name).
--
-- Games need a real host user (matches.host_id -> your account). Find yours with:
--     select id, email from auth.users order by created_at;
-- then paste it into v_host below. You'll appear as the HOST of every seeded game
-- (so the Join button is disabled on them) — that's fine for testing the map and
-- distance sorting. Use a *different* real user id if you want to test joining.
--
-- Safe-ish to re-run: it skips any facility that already has a seeded game.

do $$
declare
  v_host    uuid := 'PASTE-YOUR-USER-ID-HERE';   -- <-- from auth.users
  v_names   text[] := array[
    'Colorado Rapids Castle Rock Indoor',
    'SoccerHaus Sports and Events Center',
    'Let''s Play Soccer - Centennial',
    'TOCA Soccer Denver',
    'The Edge Sports Center',
    'Foothills Fieldhouse',
    'Skyline Indoor Soccer Center',
    'South Suburban Sports Dome',
    'Apex Field House',
    'Westminster Sports Center'
  ];
  v_sizes   text[] := array['5v5','6v6','7v7'];
  v_skills  text[] := array['all','beginner','intermediate','advanced'];
  v_genders text[] := array['coed','coed','mens','womens'];
  f         record;
  v_field   uuid;
  v_slot    uuid;
  v_match   uuid;
  v_start   timestamptz;
  v_size    text;
  v_price   numeric;
  i         int := 0;
begin
  for f in
    select id, name from public.facilities
    where name = any(v_names)
    order by name
  loop
    i := i + 1;

    -- Skip facilities that already have a seeded game (idempotent-ish).
    if exists (
      select 1 from public.matches m
      join public.slots s on s.id = m.slot_id
      where s.facility_id = f.id
    ) then
      continue;
    end if;

    v_size  := v_sizes[1 + (i % array_length(v_sizes, 1))];
    v_price := 150 + (i % 4) * 20;
    -- Spread kickoffs across the next ~10 evenings so all are upcoming.
    v_start := date_trunc('day', now()) + make_interval(days => i, hours => 18 + (i % 3));

    insert into public.fields (facility_id, name, size, surface, default_price)
    values (f.id, 'Main Field', v_size, 'turf', v_price)
    returning id into v_field;

    insert into public.slots (facility_id, field_id, start_time, end_time, field_size, base_price, status)
    values (f.id, v_field, v_start, v_start + interval '90 minutes', v_size, v_price, 'claimed')
    returning id into v_slot;

    insert into public.matches
      (slot_id, host_id, skill_level, gender_mix, player_cap, min_players, description, status)
    values
      (v_slot, v_host,
       v_skills[1 + (i % array_length(v_skills, 1))],
       v_genders[1 + (i % array_length(v_genders, 1))],
       12, 6, 'Pickup game at ' || f.name, 'open')
    returning id into v_match;

    -- Put the host on the roster as confirmed (mirrors what host_match does).
    insert into public.reservations (
      match_id, player_id, status, payment_status, exemption_reason,
      amount_paid_cents, position
    )
    values (v_match, v_host, 'confirmed', 'exempt_host', 'host', 0, 'any');
  end loop;
end $$;

-- Verify what got created:
select fac.name, fac.city, s.start_time, m.skill_level, m.gender_mix, m.status
from public.matches m
join public.slots s      on s.id = m.slot_id
join public.facilities fac on fac.id = s.facility_id
order by s.start_time;
