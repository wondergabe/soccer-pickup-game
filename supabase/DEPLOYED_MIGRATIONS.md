# Deployed migration policy

The production migration history was read from the linked `Pickup App` project
on 2026-07-26 and refreshed on 2026-07-27 with:

```sh
supabase migration list --linked
```

The corresponding local SQL files are recorded in
`deployed_migrations.sha256`. The static migration gate fails if any recorded
file is edited or deleted. Fix deployed behavior with a new forward migration.

The manifest locks the repository's accepted representation of deployed SQL.
It does not prove that the remote database stored the exact same file bytes.
That additional assurance comes from successfully replaying the complete
migration chain and comparing the resulting schema with the linked project.

After deploying a new migration:

1. Confirm its local and remote timestamp with
   `supabase migration list --linked`.
2. Append its SHA-256 and path to `deployed_migrations.sha256`.
3. Commit the migration and manifest update together.

Never add a migration to the manifest before the remote history confirms it.

## Pending at the 2026-07-26 audit

The linked production history did not contain these local migration versions:

- `20260726070000` sustainable game pricing
- `20260726130000` support cases
- `20260726140000` safety moderation
- `20260726141000` safety action idempotency
- `20260726150000` support/safety/push compatibility
- `20260726160000` account deletion
- `20260726170000` owner-approved facility managers
- `20260726171000` owner/operator access
- `20260726172000` facility manager approvals
- `20260726180000` paid player reservations
- `20260726190000` operational schedulers
- `20260726200000` self-service host activation

This is an audit snapshot, not deployment authorization. Re-run the linked
migration inventory immediately before every release.
