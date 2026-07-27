# Database release runbook

This runbook separates disposable staging validation from production migration
history reconciliation. The two operations solve different problems and must
not be combined.

## Fixed environment identities

Verify these project references before every remote command:

| Environment | Supabase project | Project reference | Release role |
| --- | --- | --- | --- |
| Production | `Pickup App` | `xrduhifwueagtlwibhme` | Read-only evidence until an explicitly approved release |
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

## Production history reconciliation

Production already contains the recovered foundation objects. Never execute
`20260712000000_initial_schema.sql` against production and never run
`supabase db reset --linked` while linked to production.

Reconciliation is a history-only operation:

1. Link a clean release worktree explicitly to `xrduhifwueagtlwibhme`.
2. Re-run `supabase migration list --linked`.
3. Verify the 37 deployed versions and their local hashes with
   `./scripts/check-migrations.sh`.
4. Compare a fresh schema-only production dump with the CI-replayed schema.
   Review every table, function, policy, grant, trigger, constraint, index,
   storage policy, and default privilege difference.
5. If and only if the recovered baseline is proven to represent objects that
   already exist in production, record its history row without executing it:

   ```sh
   supabase migration repair 20260712000000 \
     --status applied \
     --linked
   ```

6. Re-run `supabase migration list --linked`.
7. Run `supabase db push --linked --dry-run`. It must not propose the recovered
   baseline or any unapproved migration.
8. Capture the before/after history output, operator, timestamp, commit SHA, and
   approval in the release record.

This operation requires a separate explicit production approval even after
staging passes.

### Reconciliation rollback

If only the history row was recorded and no schema migration was started, undo
that history-only change with:

```sh
supabase migration repair 20260712000000 \
  --status reverted \
  --linked
```

Verify the linked project reference and current migration list before running
the rollback. If any schema command ran, stop and prepare a forward recovery;
do not pretend a history-table edit restores schema.

## Release decision

Production remains blocked until all of the following are true:

- The staging data-disposal gate was explicitly approved.
- The staging reset and remote pgTAP suite passed at the release commit.
- Schema equivalence was reviewed.
- Any product smoke-test prerequisites were installed and their tests passed,
  or the omitted coverage was explicitly accepted.
- The production reconciliation command and rollback were independently
  reviewed.
- A separate production release approval names the exact commit and project.
