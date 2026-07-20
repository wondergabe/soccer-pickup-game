-- Facility + field lifecycle flags.
--
-- Gives facilities a publish lifecycle (`draft` → `active` → `archived`) and lets
-- a facility take an individual field offline (`is_active`) without deleting it.
-- Only `active` facilities and `is_active` fields should reach the player-facing
-- discovery feed + map; the filtering itself lives in client-side PostgREST selects
-- (see the note at the bottom), so this migration only adds the columns.
--
-- Apply with:  supabase db push   (or paste into the SQL editor)

-- 1. Facility status enum + column ----------------------------------------

-- CREATE TYPE has no IF NOT EXISTS, so guard it so the migration re-applies
-- cleanly (mirrors the pg_cron guard in the detail-context migration).
do $$
begin
    if not exists (select 1 from pg_type where typname = 'facility_status') then
        create type public.facility_status as enum ('draft', 'active', 'archived');
    end if;
end;
$$;

-- New facilities start as drafts and must be explicitly published.
alter table public.facilities
    add column if not exists status public.facility_status not null default 'draft';

-- Backfill: everything that already exists is live, so mark it active.
update public.facilities set status = 'active';

-- 2. Field on/off switch ---------------------------------------------------

-- Defaults to true so existing fields keep surfacing; a facility can flip a
-- single field offline without deleting it (and losing its rules/history).
alter table public.fields
    add column if not exists is_active boolean not null default true;

-- 3. Discovery filtering ---------------------------------------------------

-- The open-slots feed and the Nearby map are built from client-side PostgREST
-- selects, NOT a view or RPC, so there is nothing to change server-side here.
-- The status='active' / is_active=true filters must be added to those selects
-- in Swift (see the accompanying report) — deliberately left out of this
-- migration so the schema change ships independently of the client change.
