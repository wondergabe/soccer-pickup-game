# Database release runbook

This runbook separates disposable staging validation from production migration
history reconciliation. The two operations solve different problems and must
not be combined.

## Fixed environment identities

Verify these project references before every remote command:

| Environment | Supabase project | Project reference | Release role |
| --- | --- | --- | --- |
| Production | `Pickup App` | `xrduhifwueagtlwibhme` | Explicitly approved, exact-commit releases only |
| Staging | `kickr-test` | `drcysaebqkelijbpxtln` | Destructive validation only after its data-disposal gate passes |

Do not rely on the CLI's previous link. Run `supabase projects list`, link the
intended project explicitly, and repeat the project reference in the release
record before any remote mutation.

## Required commit gates

The exact release commit must pass:

1. `./scripts/check-migrations.sh`
2. `supabase db start`
3. `supabase db reset`
4. `supabase test db`
5. GitHub's `Migration Static Checks` and `Fresh Database Replay` checks

Record the commit SHA and GitHub Actions run URL. A later commit invalidates the
evidence and must pass the gates again.

## Staging assessment

Read-only inspection on 2026-07-27 found:

- 16 migration versions match this repository.
- 23 local migration versions are absent remotely.
- 25 remote migration versions are absent locally.
- The public schema has 23 tables. Estimated non-empty data includes 48
  facilities, 16 CMS pages, 14 FAQs, three profiles, three matches, and one
  reservation.
- Supabase reports no restorable backup and no point-in-time recovery.
- No Edge Functions or project secrets are configured.

This history is too divergent for `supabase db push`. Do not repair individual
staging versions until they appear aligned; that would hide unknown schema
differences instead of testing the recovered chain.

### Staging data-disposal gate

Before resetting staging, obtain explicit approval that all data in
`drcysaebqkelijbpxtln` may be destroyed. If any data must survive, stop and
create a verified logical backup outside the project first.

Immediately before approval is exercised, repeat these read-only checks:

```sh
supabase projects list
supabase migration list --linked
supabase inspect db table-stats --linked
supabase backups list --project-ref drcysaebqkelijbpxtln
```

If the linked project reference is not `drcysaebqkelijbpxtln`, stop.

### Staging reset and validation

After the data-disposal gate passes:

```sh
supabase db reset --linked --no-seed
supabase migration list --linked
supabase test db --linked
supabase inspect db table-stats --linked
```

Expected results:

- The reset completes without migration repair.
- Every local migration version appears remotely.
- No remote-only migration remains.
- All pgTAP security assertions pass.
- The database contains schema only, apart from platform-managed rows and any
  rows intentionally created by migrations.

The reset validates the complete chain on Supabase infrastructure. It does not
validate a data-preserving production upgrade. Payment, cancellation, push,
scheduler, and account-deletion smoke tests remain blocked until staging has
reviewed test data, the required Edge Functions, and non-production secrets.

## Production history verification

Production already contains the recovered foundation objects. Never execute
`20260712000000_initial_schema.sql` against production and never run
`supabase db reset --linked` while linked to production.

The 2026-07-27 production preflight confirmed that the recovered baseline and
twelve later launch migrations were already recorded as applied. The release
subsequently applied the reviewed private profile RLS correction. Repository
promotion and follow-up verification must therefore preserve all 51 versions:

1. Link a clean release worktree explicitly to `xrduhifwueagtlwibhme`.
2. Re-run `supabase migration list --linked`.
3. Verify all 51 deployed versions and their local hashes with
   `./scripts/check-migrations.sh`.
4. Confirm there are no local-only or remote-only versions.
5. Run `supabase db push --linked --dry-run`. It must not propose the recovered
   baseline or any unapproved migration.
6. Capture the history output, operator, timestamp, commit SHA, and
   approval in the release record.

Do not revert the baseline history row. Later production migrations are already
recorded after it, so deleting that row would recreate the mismatch this work
is intended to remove. Any future correction must be a separately reviewed
forward recovery.

## Release decision

Repository promotion remains blocked until all of the following are true:

- The complete production migration chain and remote history match.
- Static checks, clean replay, database security tests, Edge Function tests,
  and application tests pass at the release commit.
- `supabase db push --linked --dry-run` proposes no database change.
- A production release approval names the exact commit and project.

Resetting `kickr-test` is optional and is not required to promote repository
history that is already deployed. Its data-disposal gate remains mandatory if
a future task explicitly chooses to rebuild it.
