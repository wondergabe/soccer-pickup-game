-- favorite_facilities: per-user favorited venues.
--
-- Backs the heart toggle on the games feed. `GamesViewModel.favoriteFacilityIds`
-- reads this to re-rank the feed (MatchRanker boosts favorited facilities) and to
-- drive the filled/empty heart on each MatchCard. The table was referenced by the
-- shipped iOS client (ProfileService.favoriteFacilityIds/addFavorite/removeFavorite)
-- before it existed in the schema, so every tap threw
-- "Could not find the table 'public.favorite_facilities' in the schema cache".
--
-- Shape mirrors the client exactly: composite (user_id, facility_id) key so
-- addFavorite's upsert(onConflict: "user_id,facility_id") is idempotent, and the
-- reads filter on user_id / select facility_id.
--
-- Ownership convention: `user_id` is a bare uuid holding auth.uid() (no FK to
-- auth.users), matching reservations.player_id / host_ratings.rater_id. Only
-- facility_id — a reference to a public table — carries a real FK with cascade.

create table if not exists public.favorite_facilities (
    user_id     uuid not null,
    facility_id uuid not null references public.facilities (id) on delete cascade,
    created_at  timestamptz not null default now(),
    primary key (user_id, facility_id)
);

-- The primary key's leading column (user_id) already indexes the
-- `where user_id = auth.uid()` read; no additional index is needed.

alter table public.favorite_facilities enable row level security;

-- A player sees, adds, and removes only their own favorites. Favorites are
-- insert/delete only, so no UPDATE policy is exposed.
drop policy if exists "players read own favorites" on public.favorite_facilities;
create policy "players read own favorites"
    on public.favorite_facilities for select to authenticated
    using (user_id = auth.uid());

drop policy if exists "players add own favorites" on public.favorite_facilities;
create policy "players add own favorites"
    on public.favorite_facilities for insert to authenticated
    with check (user_id = auth.uid());

drop policy if exists "players remove own favorites" on public.favorite_facilities;
create policy "players remove own favorites"
    on public.favorite_facilities for delete to authenticated
    using (user_id = auth.uid());
