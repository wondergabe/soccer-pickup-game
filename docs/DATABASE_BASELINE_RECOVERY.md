# Database baseline recovery

The original migration chain was not reproducible from an empty database. Its
first tracked migration, `20260713000000_payments.sql`, already depended on
application tables that no tracked migration created.

The original saved Supabase SQL Editor queries were recovered on 2026-07-27 and
consolidated into `20260712000000_initial_schema.sql`. The recovered baseline,
full production chain, and database security suite must continue to replay
successfully in CI.

## Evidence captured on 2026-07-26

- The first audit found 37 applied migration versions. The 2026-07-27 release
  preflight found 50, including the recorded baseline and twelve launch
  migrations applied after the audit. The release then added the forward-only
  profile RLS correction as version 51. Their local files are hash-locked by
  `supabase/deployed_migrations.sha256`.
- A read-only `supabase gen types typescript --linked --schema public` snapshot
  found 29 tables, 73 functions, and 3 enums in `public`.
- The live schema contains all ten missing foundation tables: `facilities`,
  `fields`, `availability_rules`, `slots`, `matches`, `reservations`,
  `profiles`, `game_stats`, `field_blackouts`, and `host_applications`.
- The linked project uses PostgreSQL 17. Local configuration now matches it.
- A schema-only dump could not run on this machine because the Supabase CLI
  requires Docker for its dump container and Docker is not installed.
- The production project reports no physical backup catalog and has PITR
  disabled.
- The production project's only Supabase branch is its default branch, which
  reports `MIGRATIONS_FAILED`; no isolated preview branch is available.
- The separate `kickr-test` project contains 23 public tables, including the
  ten foundation tables, but its migration history also begins at
  `20260713000000` and diverges later. It therefore proves schema presence, not
  schema origin.
- Every Git branch back to the initial commit and every SQL file under the
  local Apps workspace was searched; none contains the foundation DDL.
- The signed-in Supabase SQL Editor retained the original saved setup queries.
  Their exact schema SQL supplied the missing foundation without inferring it
  from client models or generated API types.
- Fresh-database CI exposed one additional prerequisite that was not present in
  the saved setup queries: `public.rls_auto_enable()`. Its exact production
  function definition, `ensure_rls` event-trigger configuration, and final ACL
  were recovered read-only from the live PostgreSQL catalogs and restored to
  the baseline. The deployed migration that references it remains unchanged.
- The next clean replay reached the final CMS migration and exposed a second
  manual foundation: `cms_pages` plus the four `seo_*` content tables. Their
  saved table definitions, constraints, indexes, RLS/grants, public read RPCs,
  and `cms-media` bucket setup were consolidated into the baseline. Content
  seed rows and superseded write-RPC definitions were deliberately excluded;
  the deployed CMS operator migrations remain unchanged.
- Both clean replays then passed, but the RLS suite showed that the migration
  runner lacked the table privileges production grants before RLS evaluation.
  A read-only `pg_default_acl` inspection confirmed matching table, sequence,
  and function defaults for both `postgres` and platform-owned
  `supabase_admin`. The baseline restores the `postgres` defaults used by the
  migration owner before foundation objects are created; Supabase bootstrap
  remains responsible for `supabase_admin`. Existing hardening migrations can
  then apply their targeted revokes unchanged.

Generated API types are discovery evidence only. They omit policies, grants,
indexes, triggers, constraints, extensions, and other DDL required for a
canonical baseline.

## Safety rules

- Never run `supabase db reset --linked` against production. It drops the
  remote schema before replaying local migrations.
- Never edit or delete a migration listed in
  `supabase/deployed_migrations.sha256`. Correct deployed behavior with a new
  forward migration.
- Do not prepend a dump of today's production schema to the historical chain.
  Later migrations would attempt to create or alter objects already represented
  by that dump.
- Do not use `supabase migration repair` until a reviewed reconciliation plan
  proves the remote schema is correct and only the history table is wrong.
- Perform recovery in an isolated branch and a disposable local or staging
  database. Production is a read-only evidence source during this work.

## Preferred recovery inputs

Use the first available source, in this order:

1. The original schema or migration files from before
   `20260713000000_payments.sql`.
2. A database backup from immediately before that migration.
3. A current schema-only production dump plus a reviewed reverse-diff of every
   tracked migration. This is the last resort because it requires reconstructing
   the earlier foundation state.

The first source was recovered from the original saved SQL Editor queries on
2026-07-27. Seed facilities, test accounts, personal account updates, and
placeholder photo data were deliberately excluded from the baseline migration.

## Recovery procedure

1. Install and start a Docker-compatible runtime outside this repository.
   Confirm adequate disk and memory before starting the local stack.
2. Capture the current remote schema as read-only evidence:

   ```sh
   supabase db dump --linked --schema public \
     --file /tmp/kickr-production-public.sql
   ```

3. Review `20260712000000_initial_schema.sql`. It contains only the schema that
   existed before the tracked chain began. Preserve every deployed migration
   byte-for-byte.
4. Replay the complete chain locally:

   ```sh
   supabase db start
   supabase db reset
   ```

5. Dump the resulting local schema and compare it with the production snapshot.
   Review every difference; do not normalize away policy, grant, trigger,
   constraint, or function differences.
6. Add database tests under `supabase/tests` for anonymous, player, host,
   facility operator, and admin access, including denied paths.
7. Apply the chain as an upgrade to a disposable staging clone containing
   production-shaped data. Run the release checklist's payment, cancellation,
   account-deletion, scheduler, and access-control smoke tests.
8. Commit the recovered foundation, tests, comparison evidence, and any
   forward-only corrections as a dedicated stabilization change.

## Completion criteria

Recovery is complete only when:

- `./scripts/check-migrations.sh` passes.
- `supabase db reset` succeeds from an empty local database.
- The resulting schema matches production or every difference is approved and
  represented by a forward migration.
- Role-based database tests pass.
- The upgrade succeeds in disposable staging without repairing production
  history.

The 2026-07-27 production preflight confirmed that the recovered baseline is
already recorded as applied and that its creation statements were not pending.
Future releases must verify that history row and must never execute the
baseline against production.
