# Release checklist

Copy this checklist into the release pull request. A release is blocked when a
required item has no evidence or named owner.

## Before merge

- [ ] Pull request has one primary purpose and a reviewable diff.
- [ ] `Quality / Edge Functions` passes.
- [ ] `Quality / Migration Static Checks` passes.
- [ ] `Quality / Fresh Database Replay` passes.
- [ ] `Quality / iOS Build and Unit Tests` passes.
- [ ] New behavior has tests for its success and failure paths.
- [ ] Every production-applied migration is tracked by Git and recorded in the
      deployed hash manifest.
- [ ] Deployed migrations were not edited or deleted.
- [ ] New migrations were tested as both a fresh install and an upgrade.
- [ ] The fresh-install schema was compared with the linked schema and any
      intentional drift is documented.
- [ ] RLS behavior was tested for anonymous, player, host, facility operator,
      and admin roles where applicable.
- [ ] No production secret or service-role key is present in the app or diff.
- [ ] User-facing, legal, payment, or data-retention changes are documented.

## Staging

- [ ] Database migrations applied successfully.
- [ ] Edge Functions deployed with test-mode Stripe configuration.
- [ ] New account, sign-in, onboarding, and legal consent work.
- [ ] Free game join and leave work.
- [ ] Paid join completes exactly once when the request is repeated.
- [ ] Payment recovery works if the app stops before confirmation.
- [ ] Refund preview and execution agree at policy boundaries.
- [ ] Full-game waitlist and promotion work.
- [ ] Host cancellation produces the expected refunds and notifications.
- [ ] Account deletion produces the documented retention result.
- [ ] Reconciliation, scheduler, and push-dispatch health are visible.

## TestFlight

- [ ] Install from a clean device state.
- [ ] Upgrade from the previous production build.
- [ ] Smoke test iPhone and iPad layouts.
- [ ] Verify universal links, notifications, Apple Pay presentation, HealthKit
      permission copy, and account deletion entry points.
- [ ] Confirm crash reporting and release identifiers are visible.

## Release

- [ ] Create a versioned release note with app build, commit, migrations, and
      Edge Function revisions.
- [ ] Name the release operator and incident owner.
- [ ] Confirm production backups and the forward-fix plan.
- [ ] Verify dashboards and alerts before rollout.
- [ ] Record release start and completion times.

## After release

- [ ] Watch authentication, checkout, refund, webhook, reconciliation, push,
      and crash signals.
- [ ] Run one real production smoke journey that does not create false customer
      or financial data.
- [ ] Record defects and follow-up work; do not silently patch production.
- [ ] Tag the known-good commit.
