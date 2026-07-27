-- Canonical application foundation.
--
-- Recovered on 2026-07-27 from the original saved Supabase SQL Editor queries:
-- Profiles; Facilities + Slots; Matches + Reservations; identity, details,
-- min-players, waitlist; Add the missing host flag; Health Stats; Facility
-- Images; Profile Fields & Updates; Facility backend — Phase 1; Flag Facility
-- Manager; Applications; and Per-field blackouts.
--
-- Seed facilities, test users, personal account updates, and placeholder photo
-- data from those saved queries are intentionally excluded. This migration
-- predates the first tracked production migration and must never be executed
-- against an existing environment that already contains these objects.

-- Reproduce the Supabase-managed default privileges that were active when the
-- original SQL Editor queries and later production migrations ran. RLS still
-- determines row access; later migrations deliberately revoke narrower table,
-- column, and function privileges where required.
alter default privileges for role postgres in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  grant all on sequences to anon, authenticated, service_role;
alter default privileges for role postgres in schema public
  revoke execute on functions from public;
alter default privileges for role postgres in schema public
  grant execute on functions to anon, authenticated, service_role;

alter default privileges for role supabase_admin in schema public
  grant all on tables to postgres, anon, authenticated, service_role;
alter default privileges for role supabase_admin in schema public
  grant all on sequences to postgres, anon, authenticated, service_role;
alter default privileges for role supabase_admin in schema public
  revoke execute on functions from public;
alter default privileges for role supabase_admin in schema public
  grant execute on functions to postgres, anon, authenticated, service_role;

-- Profiles -------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  skill_level text,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

create policy "Profiles are viewable by authenticated users"
  on public.profiles for select
  to authenticated
  using (true);

create policy "Users can insert their own profile"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id);

create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using (auth.uid() = id);

create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, new.raw_user_meta_data ->> 'display_name');
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Facilities and slots -------------------------------------------------------

create table public.facilities (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  address text,
  city text,
  latitude double precision,
  longitude double precision,
  contact_phone text,
  created_at timestamptz not null default now()
);

alter table public.facilities enable row level security;

create policy "Facilities are viewable by authenticated users"
  on public.facilities for select
  to authenticated
  using (true);

create table public.slots (
  id uuid primary key default gen_random_uuid(),
  facility_id uuid not null references public.facilities (id) on delete cascade,
  start_time timestamptz not null,
  end_time timestamptz not null,
  field_size text not null,
  base_price double precision not null,
  status text not null default 'open',
  created_at timestamptz not null default now()
);

create index slots_open_start_idx on public.slots (status, start_time);

alter table public.slots enable row level security;

create policy "Slots are viewable by authenticated users"
  on public.slots for select
  to authenticated
  using (true);

-- Matches and reservations ---------------------------------------------------

create table public.matches (
  id uuid primary key default gen_random_uuid(),
  slot_id uuid not null unique references public.slots (id) on delete cascade,
  host_id uuid not null references auth.users (id) on delete cascade,
  skill_level text not null,
  gender_mix text not null,
  player_cap int not null check (player_cap > 0),
  status text not null default 'open',
  created_at timestamptz not null default now()
);

alter table public.matches enable row level security;

create policy "Matches are viewable by authenticated users"
  on public.matches for select
  to authenticated
  using (true);

create policy "Hosts can update their own match"
  on public.matches for update
  to authenticated
  using (host_id = auth.uid());

create table public.reservations (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  player_id uuid not null references auth.users (id) on delete cascade,
  payment_status text not null default 'free',
  created_at timestamptz not null default now(),
  unique (match_id, player_id)
);

create index reservations_match_idx on public.reservations (match_id);

alter table public.reservations enable row level security;

create policy "Reservations are viewable by authenticated users"
  on public.reservations for select
  to authenticated
  using (true);

create policy "Players can RSVP themselves"
  on public.reservations for insert
  to authenticated
  with check (player_id = auth.uid());

create policy "Players can cancel their own RSVP"
  on public.reservations for delete
  to authenticated
  using (player_id = auth.uid());

create or replace function public.enforce_roster_cap()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  cap int;
  taken int;
begin
  select player_cap into cap
  from public.matches
  where id = new.match_id
  for update;

  if cap is null then
    raise exception 'Match not found';
  end if;

  select count(*) into taken
  from public.reservations
  where match_id = new.match_id;

  if taken >= cap then
    raise exception 'Game is full' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger reservations_enforce_cap
  before insert on public.reservations
  for each row execute function public.enforce_roster_cap();

create or replace function public.sync_match_fullness()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  mid uuid := coalesce(new.match_id, old.match_id);
  cap int;
  taken int;
begin
  select player_cap into cap
  from public.matches
  where id = mid;

  select count(*) into taken
  from public.reservations
  where match_id = mid;

  update public.matches
  set status = case
    when status = 'cancelled' then 'cancelled'
    when taken >= cap then 'full'
    else 'open'
  end
  where id = mid;

  return null;
end;
$$;

create trigger reservations_sync_fullness
  after insert or delete on public.reservations
  for each row execute function public.sync_match_fullness();

create or replace function public.host_match(
  p_slot_id uuid,
  p_skill_level text,
  p_gender_mix text,
  p_player_cap int
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_match_id uuid;
  slot_status text;
begin
  select status into slot_status
  from public.slots
  where id = p_slot_id
  for update;

  if slot_status is null then
    raise exception 'Slot not found';
  end if;
  if slot_status <> 'open' then
    raise exception 'Slot is no longer available';
  end if;

  insert into public.matches (
    slot_id,
    host_id,
    skill_level,
    gender_mix,
    player_cap
  )
  values (
    p_slot_id,
    auth.uid(),
    p_skill_level,
    p_gender_mix,
    p_player_cap
  )
  returning id into new_match_id;

  update public.slots
  set status = 'claimed'
  where id = p_slot_id;

  insert into public.reservations (match_id, player_id)
  values (new_match_id, auth.uid());

  return new_match_id;
end;
$$;

alter publication supabase_realtime add table public.reservations;
alter publication supabase_realtime add table public.matches;

-- Player identity, match detail, and waitlist --------------------------------

alter table public.profiles
  add column if not exists is_host boolean not null default false;

alter table public.matches
  add column if not exists min_players int not null default 0;

alter table public.matches
  add column if not exists description text;

alter table public.reservations
  add column if not exists status text not null default 'confirmed';

alter table public.reservations
  add column if not exists position text not null default 'any';

alter table public.reservations
  add column if not exists note text;

drop function if exists public.host_match(uuid, text, text, int);

create or replace function public.host_match(
  p_slot_id uuid,
  p_skill_level text,
  p_gender_mix text,
  p_player_cap int,
  p_min_players int,
  p_description text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_match_id uuid;
  slot_status text;
begin
  if not exists (
    select 1
    from public.profiles
    where id = auth.uid() and is_host
  ) then
    raise exception 'Only approved hosts can create games';
  end if;

  select status into slot_status
  from public.slots
  where id = p_slot_id
  for update;

  if slot_status is null then
    raise exception 'Slot not found';
  end if;
  if slot_status <> 'open' then
    raise exception 'Slot is no longer available';
  end if;

  insert into public.matches (
    slot_id,
    host_id,
    skill_level,
    gender_mix,
    player_cap,
    min_players,
    description
  )
  values (
    p_slot_id,
    auth.uid(),
    p_skill_level,
    p_gender_mix,
    p_player_cap,
    p_min_players,
    p_description
  )
  returning id into new_match_id;

  update public.slots
  set status = 'claimed'
  where id = p_slot_id;

  insert into public.reservations (match_id, player_id)
  values (new_match_id, auth.uid());

  return new_match_id;
end;
$$;

drop trigger if exists reservations_enforce_cap on public.reservations;
drop function if exists public.enforce_roster_cap();

create or replace function public.assign_reservation_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  cap int;
  confirmed int;
begin
  select player_cap into cap
  from public.matches
  where id = new.match_id
  for update;

  if cap is null then
    raise exception 'Match not found';
  end if;

  select count(*) into confirmed
  from public.reservations
  where match_id = new.match_id and status = 'confirmed';

  new.status := case
    when confirmed < cap then 'confirmed'
    else 'waitlist'
  end;

  return new;
end;
$$;

create trigger reservations_assign_status
  before insert on public.reservations
  for each row execute function public.assign_reservation_status();

create or replace function public.promote_from_waitlist()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  cap int;
  confirmed int;
  next_id uuid;
begin
  if old.status <> 'confirmed' then
    return null;
  end if;

  select player_cap into cap
  from public.matches
  where id = old.match_id
  for update;

  select count(*) into confirmed
  from public.reservations
  where match_id = old.match_id and status = 'confirmed';

  if confirmed < cap then
    select id into next_id
    from public.reservations
    where match_id = old.match_id and status = 'waitlist'
    order by created_at asc
    limit 1;

    if next_id is not null then
      update public.reservations
      set status = 'confirmed'
      where id = next_id;
    end if;
  end if;

  return null;
end;
$$;

create trigger reservations_promote
  after delete on public.reservations
  for each row execute function public.promote_from_waitlist();

create or replace function public.sync_match_fullness()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  mid uuid := coalesce(new.match_id, old.match_id);
  cap int;
  confirmed int;
begin
  select player_cap into cap
  from public.matches
  where id = mid;

  select count(*) into confirmed
  from public.reservations
  where match_id = mid and status = 'confirmed';

  update public.matches
  set status = case
    when status = 'cancelled' then 'cancelled'
    when confirmed >= cap then 'full'
    else 'open'
  end
  where id = mid;

  return null;
end;
$$;

-- Stats and profile identity -------------------------------------------------

create table public.game_stats (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  player_id uuid not null references auth.users (id) on delete cascade,
  goals int not null default 0,
  assists int not null default 0,
  result text,
  self_rating int,
  clean_sheet boolean not null default false,
  created_at timestamptz not null default now(),
  unique (match_id, player_id)
);

alter table public.game_stats enable row level security;

create policy "Players read their own stats"
  on public.game_stats for select
  to authenticated
  using (player_id = auth.uid());

create policy "Players insert their own stats"
  on public.game_stats for insert
  to authenticated
  with check (player_id = auth.uid());

create policy "Players update their own stats"
  on public.game_stats for update
  to authenticated
  using (player_id = auth.uid());

create policy "Players delete their own stats"
  on public.game_stats for delete
  to authenticated
  using (player_id = auth.uid());

alter table public.facilities
  add column if not exists photo_url text;

alter table public.profiles
  add column if not exists preferred_position text;

alter table public.profiles
  add column if not exists avatar_url text;

alter table public.profiles
  add column if not exists host_rating numeric;

alter table public.profiles
  add column if not exists host_rating_count int not null default 0;

create table public.host_ratings (
  id uuid primary key default gen_random_uuid(),
  host_id uuid not null references auth.users (id) on delete cascade,
  rater_id uuid not null references auth.users (id) on delete cascade,
  match_id uuid not null references public.matches (id) on delete cascade,
  stars int not null check (stars between 1 and 5),
  created_at timestamptz not null default now(),
  unique (match_id, rater_id)
);

alter table public.host_ratings enable row level security;

create policy "Ratings readable by authenticated"
  on public.host_ratings for select
  to authenticated
  using (true);

create policy "Raters insert their own"
  on public.host_ratings for insert
  to authenticated
  with check (rater_id = auth.uid());

create policy "Raters update their own"
  on public.host_ratings for update
  to authenticated
  using (rater_id = auth.uid());

create or replace function public.sync_host_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  hid uuid := coalesce(new.host_id, old.host_id);
  avg_stars numeric;
  cnt int;
begin
  select avg(stars), count(*) into avg_stars, cnt
  from public.host_ratings
  where host_id = hid;

  update public.profiles
  set host_rating = avg_stars,
      host_rating_count = coalesce(cnt, 0)
  where id = hid;

  return null;
end;
$$;

create trigger host_ratings_sync
  after insert or update or delete on public.host_ratings
  for each row execute function public.sync_host_rating();

create policy "Avatars are publicly readable"
  on storage.objects for select
  using (bucket_id = 'avatars');

create policy "Authenticated can upload avatars"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'avatars');

create policy "Authenticated can update avatars"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'avatars');

-- Facility management --------------------------------------------------------

alter table public.facilities
  add column if not exists timezone text not null default 'America/Denver';

create table public.fields (
  id uuid primary key default gen_random_uuid(),
  facility_id uuid not null references public.facilities (id) on delete cascade,
  name text not null,
  size text not null,
  surface text,
  default_price double precision not null default 0,
  created_at timestamptz not null default now()
);

alter table public.fields enable row level security;

create table public.facility_managers (
  facility_id uuid not null references public.facilities (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (facility_id, user_id)
);

alter table public.facility_managers enable row level security;

create or replace function public.is_facility_manager(f_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.facility_managers m
    where m.facility_id = f_id
      and m.user_id = auth.uid()
  );
$$;

create table public.availability_rules (
  id uuid primary key default gen_random_uuid(),
  field_id uuid not null references public.fields (id) on delete cascade,
  weekday int not null check (weekday between 0 and 6),
  start_minute int not null check (start_minute between 0 and 1439),
  end_minute int not null check (end_minute between 1 and 1440),
  slot_minutes int not null default 90 check (slot_minutes > 0),
  price double precision,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.availability_rules enable row level security;

alter table public.slots
  add column if not exists field_id uuid
  references public.fields (id) on delete cascade;

create policy "Fields readable by authenticated"
  on public.fields for select
  to authenticated
  using (true);

create policy "Managers manage fields"
  on public.fields for all
  to authenticated
  using (public.is_facility_manager(facility_id))
  with check (public.is_facility_manager(facility_id));

create policy "Managers read own membership"
  on public.facility_managers for select
  to authenticated
  using (user_id = auth.uid());

create policy "Rules readable by authenticated"
  on public.availability_rules for select
  to authenticated
  using (true);

create policy "Managers manage rules"
  on public.availability_rules for all
  to authenticated
  using (
    public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  )
  with check (
    public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  );

create policy "Managers manage slots"
  on public.slots for all
  to authenticated
  using (
    field_id is not null
    and public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  )
  with check (
    field_id is not null
    and public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  );

create or replace function public.generate_slots(days_ahead int default 14)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  created int := 0;
  r record;
  d date;
  tz text;
  s_start timestamptz;
  s_end timestamptz;
  cur int;
begin
  for r in
    select ar.*, f.facility_id, f.size, f.default_price, fac.timezone
    from public.availability_rules ar
    join public.fields f on f.id = ar.field_id
    join public.facilities fac on fac.id = f.facility_id
    where ar.active
  loop
    tz := coalesce(r.timezone, 'America/Denver');
    for i in 0..days_ahead loop
      d := (now() at time zone tz)::date + i;
      if extract(dow from d)::int = r.weekday then
        cur := r.start_minute;
        while cur + r.slot_minutes <= r.end_minute loop
          s_start := (d + (cur || ' minutes')::interval) at time zone tz;
          s_end := (
            d + ((cur + r.slot_minutes) || ' minutes')::interval
          ) at time zone tz;
          if s_start > now()
             and not exists (
               select 1
               from public.slots s
               where s.field_id = r.field_id
                 and s.start_time = s_start
             ) then
            insert into public.slots (
              facility_id,
              field_id,
              start_time,
              end_time,
              field_size,
              base_price,
              status
            )
            values (
              r.facility_id,
              r.field_id,
              s_start,
              s_end,
              r.size,
              coalesce(r.price, r.default_price),
              'open'
            );
            created := created + 1;
          end if;
          cur := cur + r.slot_minutes;
        end loop;
      end if;
    end loop;
  end loop;
  return created;
end;
$$;

-- Recovered from the production schema. This event trigger predated the
-- tracked migration chain and is referenced by the immutable
-- 20260720200824_restrict_execute_on_privileged_functions.sql migration.
create or replace function public.rls_auto_enable()
returns event_trigger
language plpgsql
security definer
set search_path to 'pg_catalog'
as $$
declare
  cmd record;
begin
  for cmd in
    select *
    from pg_event_trigger_ddl_commands()
    where command_tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      and object_type in ('table', 'partitioned table')
  loop
    if cmd.schema_name is not null
       and cmd.schema_name in ('public')
       and cmd.schema_name not in ('pg_catalog', 'information_schema')
       and cmd.schema_name not like 'pg_toast%'
       and cmd.schema_name not like 'pg_temp%' then
      begin
        execute format(
          'alter table if exists %s enable row level security',
          cmd.object_identity
        );
        raise log 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      exception
        when others then
          raise log 'rls_auto_enable: failed to enable RLS on %',
            cmd.object_identity;
      end;
    else
      raise log
        'rls_auto_enable: skip % (either system schema or not in enforced list: %.)',
        cmd.object_identity,
        cmd.schema_name;
    end if;
  end loop;
end;
$$;

grant execute on function public.rls_auto_enable() to service_role;

create event trigger ensure_rls
  on ddl_command_end
  when tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
  execute function public.rls_auto_enable();

-- CMS and SEO foundation recovered from the saved production SQL Editor
-- queries. Content seeds and superseded operator-gated write RPCs are
-- deliberately excluded; the immutable 20260726122843 and 20260726123319
-- migrations install the current CMS operator gate and write APIs.
create table public.cms_pages (
  slug text primary key
    check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  title text not null
    check (btrim(title) <> ''),
  meta_description text
    check (
      meta_description is null
      or char_length(meta_description) <= 160
    ),
  og_image_url text,
  body_html text not null default '',
  status text not null default 'draft'
    check (status in ('draft', 'published')),
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  body_json jsonb not null default '[]'::jsonb,
  page_type text not null default 'page',
  author_name text,
  canonical_url text,
  noindex boolean not null default false,
  is_template boolean not null default false,
  template_label text,
  constraint cms_pages_page_type_check
    check (page_type in ('page', 'article'))
);

create index cms_pages_status_published
  on public.cms_pages (status, published_at desc);

alter table public.cms_pages enable row level security;
revoke all on public.cms_pages from public, anon, authenticated;
grant all on public.cms_pages to service_role;

create function public.list_published_cms_pages()
returns table (
  slug text,
  title text,
  noindex boolean,
  published_at timestamptz,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path to ''
as $$
  select
    p.slug,
    p.title,
    p.noindex,
    p.published_at,
    p.updated_at
  from public.cms_pages p
  where p.status = 'published'
  order by p.published_at desc nulls last, p.slug asc;
$$;

revoke execute on function public.list_published_cms_pages() from public;
grant execute on function public.list_published_cms_pages()
  to anon, authenticated, service_role;

create table public.seo_page_meta (
  path text primary key,
  title text,
  description text
    check (
      description is null
      or char_length(description) <= 160
    ),
  updated_at timestamptz not null default now()
);

create table public.seo_faqs (
  id uuid primary key default gen_random_uuid(),
  page_group text not null
    check (page_group in ('home', 'facilities')),
  question text not null
    check (btrim(question) <> ''),
  answer text not null
    check (btrim(answer) <> ''),
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

create index seo_faqs_group_order
  on public.seo_faqs (page_group, sort_order, id);

create table public.seo_resource_pillars (
  slug text primary key
    check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  title text not null
    check (btrim(title) <> ''),
  meta_description text not null
    check (char_length(meta_description) <= 160),
  quick_answer text not null
    check (btrim(quick_answer) <> ''),
  anchor text not null
    check (btrim(anchor) <> ''),
  intro text[] not null default '{}',
  sections jsonb not null default '[]',
  sort_order integer not null default 0,
  updated_at timestamptz not null default now()
);

create table public.seo_resource_spokes (
  pillar_slug text not null
    references public.seo_resource_pillars(slug) on delete cascade,
  slug text not null
    check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  title text not null
    check (btrim(title) <> ''),
  meta_description text not null
    check (char_length(meta_description) <= 160),
  quick_answer text not null
    check (btrim(quick_answer) <> ''),
  anchor text not null
    check (btrim(anchor) <> ''),
  date_published date not null default current_date,
  sections jsonb not null default '[]',
  sort_order integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (pillar_slug, slug)
);

alter table public.seo_page_meta enable row level security;
alter table public.seo_faqs enable row level security;
alter table public.seo_resource_pillars enable row level security;
alter table public.seo_resource_spokes enable row level security;

revoke all on public.seo_page_meta from public, anon, authenticated;
revoke all on public.seo_faqs from public, anon, authenticated;
revoke all on public.seo_resource_pillars from public, anon, authenticated;
revoke all on public.seo_resource_spokes from public, anon, authenticated;

grant all on public.seo_page_meta to service_role;
grant all on public.seo_faqs to service_role;
grant all on public.seo_resource_pillars to service_role;
grant all on public.seo_resource_spokes to service_role;

create function public.get_seo_page_meta(p_path text)
returns table (
  title text,
  description text
)
language sql
stable
security definer
set search_path to ''
as $$
  select m.title, m.description
  from public.seo_page_meta m
  where m.path = p_path;
$$;

create function public.list_seo_faqs(p_group text)
returns table (
  id uuid,
  question text,
  answer text,
  sort_order integer
)
language sql
stable
security definer
set search_path to ''
as $$
  select f.id, f.question, f.answer, f.sort_order
  from public.seo_faqs f
  where f.page_group = p_group
  order by f.sort_order asc, f.id asc;
$$;

create function public.list_seo_pillars()
returns table (
  slug text,
  title text,
  meta_description text,
  quick_answer text,
  anchor text,
  intro text[],
  sections jsonb,
  sort_order integer,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path to ''
as $$
  select
    p.slug,
    p.title,
    p.meta_description,
    p.quick_answer,
    p.anchor,
    p.intro,
    p.sections,
    p.sort_order,
    p.updated_at
  from public.seo_resource_pillars p
  order by p.sort_order asc, p.slug asc;
$$;

create function public.list_seo_spokes(
  p_pillar_slug text default null
)
returns table (
  pillar_slug text,
  slug text,
  title text,
  meta_description text,
  quick_answer text,
  anchor text,
  date_published date,
  sections jsonb,
  sort_order integer,
  updated_at timestamptz
)
language sql
stable
security definer
set search_path to ''
as $$
  select
    s.pillar_slug,
    s.slug,
    s.title,
    s.meta_description,
    s.quick_answer,
    s.anchor,
    s.date_published,
    s.sections,
    s.sort_order,
    s.updated_at
  from public.seo_resource_spokes s
  where p_pillar_slug is null
     or s.pillar_slug = p_pillar_slug
  order by s.pillar_slug asc, s.sort_order asc, s.slug asc;
$$;

revoke execute on function public.get_seo_page_meta(text) from public;
revoke execute on function public.list_seo_faqs(text) from public;
revoke execute on function public.list_seo_pillars() from public;
revoke execute on function public.list_seo_spokes(text) from public;

grant execute on function public.get_seo_page_meta(text)
  to anon, authenticated, service_role;
grant execute on function public.list_seo_faqs(text)
  to anon, authenticated, service_role;
grant execute on function public.list_seo_pillars()
  to anon, authenticated, service_role;
grant execute on function public.list_seo_spokes(text)
  to anon, authenticated, service_role;

insert into storage.buckets (id, name, public)
values ('cms-media', 'cms-media', true)
on conflict (id) do nothing;

create policy "cms-media public read"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'cms-media');

-- Administration and host applications --------------------------------------

alter table public.profiles
  add column if not exists is_admin boolean not null default false;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select is_admin from public.profiles where id = auth.uid()),
    false
  );
$$;

create or replace function public.admin_set_host(
  p_email text,
  p_value boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid;
begin
  if not public.is_admin() then
    raise exception 'Not authorized';
  end if;

  select id into uid
  from auth.users
  where lower(email) = lower(p_email);

  if uid is null then
    raise exception 'No user with that email';
  end if;

  update public.profiles
  set is_host = p_value
  where id = uid;
end;
$$;

create or replace function public.admin_create_facility(
  p_name text,
  p_city text,
  p_address text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  fid uuid;
begin
  if not public.is_admin() then
    raise exception 'Not authorized';
  end if;

  insert into public.facilities (name, city, address)
  values (p_name, p_city, p_address)
  returning id into fid;

  return fid;
end;
$$;

create or replace function public.admin_add_manager(
  p_email text,
  p_facility_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid;
begin
  if not public.is_admin() then
    raise exception 'Not authorized';
  end if;

  select id into uid
  from auth.users
  where lower(email) = lower(p_email);

  if uid is null then
    raise exception 'No user with that email';
  end if;

  insert into public.facility_managers (facility_id, user_id)
  values (p_facility_id, uid)
  on conflict do nothing;
end;
$$;

create table public.host_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  message text,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users (id)
);

create unique index host_applications_one_pending
  on public.host_applications (user_id)
  where status = 'pending';

alter table public.host_applications enable row level security;

create policy "Applicants read their own"
  on public.host_applications for select
  to authenticated
  using (user_id = auth.uid());

create policy "Applicants create their own"
  on public.host_applications for insert
  to authenticated
  with check (user_id = auth.uid() and status = 'pending');

create policy "Admins read all applications"
  on public.host_applications for select
  to authenticated
  using (public.is_admin());

create or replace function public.admin_review_host_application(
  p_application_id uuid,
  p_approve boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid;
begin
  if not public.is_admin() then
    raise exception 'Not authorized';
  end if;

  select user_id into uid
  from public.host_applications
  where id = p_application_id;

  if uid is null then
    raise exception 'Application not found';
  end if;

  update public.host_applications
  set status = case when p_approve then 'approved' else 'rejected' end,
      reviewed_at = now(),
      reviewed_by = auth.uid()
  where id = p_application_id;

  if p_approve then
    update public.profiles
    set is_host = true
    where id = uid;
  end if;
end;
$$;

-- Field blackouts ------------------------------------------------------------

create table public.field_blackouts (
  id uuid primary key default gen_random_uuid(),
  field_id uuid not null references public.fields (id) on delete cascade,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

alter table public.field_blackouts enable row level security;

create policy "Blackouts readable by authenticated"
  on public.field_blackouts for select
  to authenticated
  using (true);

create policy "Managers manage blackouts"
  on public.field_blackouts for all
  to authenticated
  using (
    public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  )
  with check (
    public.is_facility_manager(
      (select facility_id from public.fields where id = field_id)
    )
  );

create or replace function public.generate_slots(days_ahead int default 14)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  created int := 0;
  r record;
  d date;
  tz text;
  s_start timestamptz;
  s_end timestamptz;
  cur int;
begin
  for r in
    select ar.*, f.facility_id, f.size, f.default_price, fac.timezone
    from public.availability_rules ar
    join public.fields f on f.id = ar.field_id
    join public.facilities fac on fac.id = f.facility_id
    where ar.active
  loop
    tz := coalesce(r.timezone, 'America/Denver');
    for i in 0..days_ahead loop
      d := (now() at time zone tz)::date + i;
      if extract(dow from d)::int = r.weekday then
        cur := r.start_minute;
        while cur + r.slot_minutes <= r.end_minute loop
          s_start := (d + (cur || ' minutes')::interval) at time zone tz;
          s_end := (
            d + ((cur + r.slot_minutes) || ' minutes')::interval
          ) at time zone tz;
          if s_start > now()
             and not exists (
               select 1
               from public.slots s
               where s.field_id = r.field_id
                 and s.start_time = s_start
             )
             and not exists (
               select 1
               from public.field_blackouts b
               where b.field_id = r.field_id
                 and b.starts_at < s_end
                 and b.ends_at > s_start
             ) then
            insert into public.slots (
              facility_id,
              field_id,
              start_time,
              end_time,
              field_size,
              base_price,
              status
            )
            values (
              r.facility_id,
              r.field_id,
              s_start,
              s_end,
              r.size,
              coalesce(r.price, r.default_price),
              'open'
            );
            created := created + 1;
          end if;
          cur := cur + r.slot_minutes;
        end loop;
      end if;
    end loop;
  end loop;
  return created;
end;
$$;
