# Engineering baseline

Baseline audit date: 2026-07-26

Branch: `feature/recurring-games`

Starting commit: `0c7f829d45afefb33e21fee91fddae23ff12b13b`

This document records evidence, not a release claim. Update it when the
worktree reaches the next known-good checkpoint.

## Current evidence

| Gate | Result | Evidence |
| --- | --- | --- |
| iOS compile and link | Pass | Clean build completed with Xcode 26.6 |
| iOS unit-test execution | Pass | All 375 Swift tests passed on iPhone 17 / iOS 26.5 |
| Swift 6 concurrency readiness | Warning | Actor-isolation warnings will become errors in Swift 6 mode |
| Edge Function tests | Pass | 27 passed, 0 failed with Deno 2.9.4 |
| Edge Function formatting | Pass | `deno fmt --check` passes for 22 files |
| Edge Function lint | Pass | `deno lint` passes for 22 files |
| Migration filename hygiene | Pass | Filenames are valid and timestamps are unique |
| Deployed migration immutability | Pass | 37 production migration files are hash-locked |
| Deployed migration containment | Pass | Two previously untracked CMS migrations were captured in `39ab1f7` |
| Linked schema discovery | Pass | Read-only type generation found 29 tables, 73 functions, and 3 enums |
| Migration baseline coverage | Pass | Original saved SQL queries were recovered into `20260712000000_initial_schema.sql` |
| Fresh database migration | Pending | Static checks pass; CI replay is configured because Docker is unavailable locally |

At audit start, the worktree contained 74 modified tracked files and 19
untracked files across pricing, account deletion, facility access, legal,
safety, discovery, and operational scheduling. It must not be represented as
one independently reviewable change.

## Stabilization order

- [x] Make the Edge Function format and lint gates green.
- [x] Free enough local disk space and complete the iOS unit-test run.
- [x] Recover the canonical schema into an initial baseline migration.
- [ ] Make the fresh database replay green.
- [ ] Add role-based database tests under `supabase/tests`.
- [x] Inventory which migrations have already reached production.
    Treat every deployed migration as immutable and use forward migrations for
    corrections.
- [x] Document the safe baseline recovery procedure in
    `DATABASE_BASELINE_RECOVERY.md`.
- [x] Inventory the mixed worktree and define dependency-ordered change slices
    in `WORKTREE_STABILIZATION_INVENTORY.md`.
- [ ] Separate the current work into reviewable changes. Where files overlap too
    heavily to split safely, create one explicit stabilization change with a
    written behavior inventory instead of pretending the changes are isolated.
- [ ] Run the staging smoke tests in `RELEASE_CHECKLIST.md`.
- [ ] Tag the resulting known-good commit before resuming feature work.

## Required change boundaries

Each future pull request should have one primary operational purpose and
include its tests and migration changes. Prefer these boundaries:

- Payment, pricing, paid reservations, refund, and reconciliation
- Account deletion and data-retention behavior
- Facility ownership, operator access, and manager approvals
- Legal and safety policy behavior
- Discovery, ranking, player position, and accessibility
- Scheduler and recurring-game operations

Cross-cutting files such as `GamesViewModel.swift`, `Match.swift`, and
`Mocks.swift` do not justify combining otherwise independent behavior.

## Known-good checkpoint definition

A commit is eligible for a baseline tag only when:

- The worktree is clean.
- GitHub quality checks are green.
- Fresh-install and upgrade migrations both succeed in staging.
- Free join, paid join, leave/refund, host cancellation, and account deletion
  smoke tests pass.
- Production configuration is not embedded in the commit.
- Release notes identify migrations, Edge Functions, operational toggles, and
  the forward-fix owner.
