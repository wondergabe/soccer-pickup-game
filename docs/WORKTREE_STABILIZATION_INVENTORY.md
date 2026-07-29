# Worktree stabilization inventory

Audit date: 2026-07-27

Branch: `feature/recurring-games`

Starting commit: `0c7f829d45afefb33e21fee91fddae23ff12b13b`

This inventory describes the current worktree; it does not assert that every
change is correct or intended.

## Scale

- 81 tracked files are modified or deleted.
- 30 untracked files exist.
- The tracked diff contains 2,426 insertions and 2,426 deletions.
- Untracked files add approximately 3,210 lines.
- The changes span database authorization, payments, account deletion,
  scheduling, hosting, legal/safety behavior, discovery, accessibility, release
  configuration, and engineering tooling.

No release or pull request should describe this as one feature.

## Immediate containment

### Production history not yet captured by Git

Production reports these migrations as applied:

- `20260726122843_cms_operators_role_gate.sql`
- `20260726123319_cms_rpcs_use_cms_operator.sql`

Their hashes are recorded in `supabase/deployed_migrations.sha256`. Commit
`39ab1f7` captured both files byte-for-byte with the manifest and policy. Do not
edit, rename, or squash them.

### Fresh replay blocker

The migration history does not create the ten core application tables. Follow
`DATABASE_BASELINE_RECOVERY.md`; do not deploy another migration until the
fresh-install chain is reproducible.

### Pending migration replacement

The tracked file
`20260726160000_account_deletion_requests.sql` is deleted and replaced by the
untracked `20260726160000_account_deletion.sql` at the same timestamp.

Production did not report this timestamp as applied at the audit. The
replacement is therefore still possible, but the deletion and replacement must
be reviewed and committed together. Re-run the production migration inventory
immediately before relying on that fact.

### Legal artifacts removed

The worktree deletes:

- `supabase/migrations/_parked/20260726120000_legal_document_lifecycle.sql`
- `supabase/ops/legal-publication-runbook.md`

At the same time, the in-app terms, privacy, refund, and legal lifecycle models
change substantially. The release owner must explicitly decide whether the
product is moving from a publication workflow to bundled policy text. Do not
treat these deletions as cleanup without legal and operational review.

## Dependency-ordered change slices

Each row is intended to become an independently reviewed commit or pull
request. If a slice cannot pass its listed gates alone, it is not actually
separable yet.

| Order | Slice | Primary contents | Dependencies | Required evidence |
| --- | --- | --- | --- | --- |
| 0A | Capture deployed history | Two deployed CMS migrations, deployed hash manifest, deployed migration policy | None | Hash gate verifies all 37 deployed files |
| 0B | Recover database foundation | Canonical pre-`20260713000000` schema and schema comparison | Trustworthy original schema or backup | Fresh `supabase db reset`, schema diff, role tests |
| 0C | Engineering gates | CI workflow, scripts, config, examples, baseline and release docs | 0B for a green migration job | Shell/YAML checks, Edge tests, iOS tests, fresh DB replay |
| 1 | Canonical player position | `PlayerPosition`, profile/roster encoding, onboarding and focused tests | Core profile/reservation schema | Legacy decode and canonical encode tests; profile round trip |
| 2 | Pricing and paid reservations backend | Sustainable pricing, paid reservations, payment/refund/reconciliation helpers and Edge Functions | 0B, then migration `20260726070000` before `20260726180000` | Fresh and upgrade migration tests; Edge tests; Stripe test-mode idempotency |
| 3 | Paid join client flow | Match payment fields, PaymentService, join state/recovery, Join sheet and payment CTAs | 1 and 2 | Swift join/recovery tests; cancel/retry/duplicate-payment smoke tests |
| 4 | Account deletion | Replacement `26160000` migration, delete-account function, profile/view-model/UI behavior and policy copy | 2 refund primitives and legal decision | Role/retention tests; host cancellation and player refund smoke tests |
| 5 | Facility authorization | Owner/operator role migration, manager approval migrations, service/model/view-model/admin UI | 0A and 0B | Admin/manager denial tests; approval audit verification |
| 6 | Legal and safety | Legal lifecycle/text, safety moderation changes, related service/UI/tests | Explicit legal publication decision | Policy version tests; moderation role and idempotency tests |
| 7 | Self-service host activation | Host activation audit/RPC and profile/application UI | 6 because activation checks moderation scope | Eligibility denial tests; atomic activation and resubmission smoke tests |
| 8 | Operational schedulers | `pg_cron` push/reconciliation jobs and removal of the payment kill switch | 2 plus deployed Vault secret and observable functions | Staging job execution, retry visibility, duplicate schedule test |
| 9 | Discovery and accessibility | Schedule filters, ranking/card/detail presentation, layout helpers and accessibility tests | 1 and 3 because shared UI uses position/payment state | Filter/ranking tests; Dynamic Type, VoiceOver, and tap-target QA |
| 10 | Distribution configuration | iOS 17 deployment target and `ExportOptions.plist` | All product slices | Archive/export test and clean-device TestFlight smoke test |

Timestamp fragments in the table are descriptive. The full filenames remain
the source of truth.

## Cross-cutting files

These files currently span more than one slice and require deliberate handling:

| File | Mixed responsibilities | Safe treatment |
| --- | --- | --- |
| `GamesViewModel.swift` | Paid checkout/recovery, position typing, schedule filtering, feed reliability, host leave | Extract pure filtering and join-state types first, or keep all dependent client behavior in one explicit stabilization slice |
| `Match.swift` | Generated pricing alias, authoritative-price rules, typed roster position, payment/exemption metadata | Land with the contract shared by slices 1–3; do not split coding-key changes from the matching migration |
| `ProfileService.swift` | Canonical position writes and self-service host activation | Separate the position signature change from the host RPC change and compile after each |
| `ProfileViewModel.swift` | Position display and host activation state | Split with the corresponding service protocol changes |
| `MatchCard.swift` and `MatchDetailView.swift` | Payment CTA semantics plus accessibility/discovery layout | Land after backend payment behavior; keep accessibility-only helpers independently testable |
| `LegalPolicyText.swift` and related policy models | Account deletion language plus broader legal publication behavior | Review slices 4 and 6 together even if committed separately |
| `Mocks.swift` | Payment, profile, facility, legal, and match-service protocol changes | Split mocks by service when practical to reduce future merge conflicts |
| `supabase/functions/_shared/payments.ts` | Join, cancellation, reconciliation, and account-deletion refund behavior | Treat as payment infrastructure; account deletion depends on its reviewed contract |

Do not use line-by-line staging to manufacture independence when a shared type
or protocol changes atomically. A temporary compile failure between commits is
evidence that the proposed boundary is wrong.

## Migration release order

After the missing foundation is recovered, pending migrations retain timestamp
order. Operationally, review them in these groups:

1. Pricing: `20260726070000`.
2. Support and safety: `20260726130000` through `20260726150000`.
3. Account deletion: replacement `20260726160000`.
4. Facility authorization: `20260726170000` through `20260726172000`.
5. Paid reservations: `20260726180000`.
6. Operational schedulers: `20260726190000`.
7. Self-service host activation: `20260726200000`.

Do not infer deployment authorization from this ordering. Before each release,
compare local timestamps with production and update the deployed hash manifest
only after the remote history confirms application.

## Stop conditions

Stop the release when any of these is true:

- A production-applied migration is untracked, edited, deleted, or missing from
  the deployed manifest.
- A fresh database cannot replay the entire migration chain.
- A slice requires an uncommitted file assigned to a later slice.
- Database authorization has no denied-path test.
- Payment, deletion, or scheduler behavior has only unit tests and no staging
  evidence.
- Legal policy text changes without a named approver and version decision.
- The archive cannot be installed and exercised on the supported minimum iOS
  version.

## Next executable slice

**Validate database foundation replay** is now the next required slice.
Production history was captured in `39ab1f7`, and the original saved Supabase
SQL Editor queries were recovered into
`20260712000000_initial_schema.sql`.

Do not describe the migration workflow as green or deploy a pending migration
until the recovered foundation and full chain pass a fresh replay.
