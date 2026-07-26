# Legal publication runbook

Feature 2 is intentionally fail-closed. Applying the migration does not publish
legal text and does not satisfy any release control.

## Required approved inputs

Before production publication, record evidence for every
`legal_release_controls` row and supply counsel-approved document bodies for:

- Player Terms, Privacy Policy, Refund Policy, Community Standards, and Safety
  Guidelines.
- Host Addendum, Host Standards/game-day responsibilities, incident procedure,
  compensation statement, and any applicable classification/insurance terms.
- The separately executed Facility Partner Agreement, rate card/order form,
  inventory/access/cancellation terms, insurance/indemnity terms, invoice
  schedule, and data-sharing terms. These are not player-app clickwrap.

The unresolved business/counsel facts are:

- kickr’s characterization when it procures field time, schedules inventory,
  sets the retail price, collects payments, and issues refunds;
- whether the complimentary host spot is compensation, the host’s
  classification, and whether any host may receive cash;
- facility contracting party, invoice/payment process, and B2B workflow;
- tax treatment of the all-in player price;
- early-stoppage refund rule and matching server behavior;
- insurance requirements for kickr, hosts, and facilities;
- DMCA agent details and legal notice mailing address;
- the complete data/log/payment/booking/content/safety retention schedule,
  de-identification rules, legal-hold exceptions, and enforcement jobs;
- account-deletion scope, exceptions, future-paid-reservation outcome, identity
  verification, appeal route, and completion estimate;
- monitored owners for legal, privacy, refund, support, community, and safety
  contacts;
- counsel-approved liability, waiver, arbitration, safety, enforcement, and
  appeal wording.

Do not enter a processor, limit, address, period, or legal characterization from
an engineering assumption.

## Publication sequence

1. Apply `20260726120000_legal_document_lifecycle.sql`.
2. Insert each canonical document as `draft`, including the semantic version,
   exact Markdown body, app checksum, web checksum, contact, explicit
   `unresolved_decisions`, effective date, acceptance/re-consent flags, and
   product/contact readiness flags.
3. Publish byte-identical substantive content to the website. Confirm the app,
   website, and generated canonical checksum are identical.
4. Approve the deletion policy with `approve_account_deletion_policy`; this
   stores the user-facing summaries/timing and satisfies its linked control.
5. Set every other release control with `set_legal_release_control` only after
   its evidence exists. The database records an append-only control audit.
6. Call `approve_legal_document` with the internal counsel-approval reference.
7. Call `publish_legal_document` with an audit reason. The RPC rejects
   pre-release versions, missing controls, missing dates, checksum differences,
   unresolved decisions, unowned contacts, and unavailable product controls.
8. Ship the iOS bundle whose semantic versions and checksums match the published
   records. The app blocks normal use on any mismatch.
9. Verify a new signup creates server-stamped acceptance evidence and a material
   update requires re-consent while receipts, eligible booking cancellation, and
   account deletion remain reachable.

Never update a published body. Create and approve a new semantic version.
