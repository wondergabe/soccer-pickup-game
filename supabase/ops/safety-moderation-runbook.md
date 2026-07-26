# Safety moderation launch runbook

This runbook activates Feature 4 after the pricing, legal, and support migrations.
It does not represent kickr as emergency services.

## Deploy

1. Review and approve the provisional policy values:
   - `safety_report_hourly_limit = 5`
   - `safety_report_daily_limit = 20`
   - `moderation_appeal_window_hours = 336` (14 days)
   - `safety_record_retention_days = 730`
2. Apply migrations in timestamp order. The safety migration depends on
   `20260726130000_support_cases.sql`.
3. Grant active operators a `support_staff_roles.role` of `safety_moderator` or
   confirm their administrator role. Do not distribute service-role credentials.
4. Schedule `expire_moderation_actions()` with a service-role job at least hourly.
   Capability checks honor `ends_at` immediately even if the cleanup job is late.
5. Ensure `dispatch-push` remains scheduled. Safety pushes use only the neutral
   `safety_report_update` and `safety_account_update` templates.
6. Run `supabase/ops/verify_safety_rls.sql`.
7. Test with separate reporter, subject, moderator, and unrelated-player accounts.

## Required security checks

- The subject and unrelated player cannot select `safety_reports`, reporter
  identity, evidence, appeals, audit records, or internal rationale.
- The subject cannot discover who blocked them from table access or an RPC.
- A reporter can read only requester-safe receipts: report id, case number,
  limited status, and creation time.
- A forged moderator RPC call receives SQLSTATE `42501`.
- Evidence uploads are private, limited to approved MIME types and 10 MB, scoped
  to the reporter's case path, and readable only by an authorized operator.
- Notification titles/bodies contain no allegation, category, reporter, evidence,
  or internal risk information.
- Server triggers reject a new join or host assignment while the relevant
  moderation scope is active.
- An existing reservation remains present after a personal block or moderation
  action. Paid future conflicts appear in `safety_booking_reviews`.

## Triage and severe incidents

- `S0` means the reporter selected immediate danger. The product tells them to
  contact 911 or the appropriate local emergency service first; an in-app report
  does not dispatch help.
- `S0` and `S1` reports must have a named on-call owner during supported game
  windows before launch. Do not publish an external response-time guarantee.
- Temporary actions require `ends_at` or `review_at` and must not imply a final
  finding.
- Raw report count is an abuse signal only. Never ban based solely on volume.
- Do not require the reporter to contact or confront the subject.

## Paid shared-game conflicts

Personal blocking never deletes, cancels, transfers, or refunds a reservation.
When moderation requires separation:

1. Work the corresponding `safety_booking_reviews` task.
2. Confirm the payment and current refund state.
3. Offer any transfer only with the player's explicit consent.
4. If kickr requires separation, kickr owns the documented refund or transfer
   outcome.
5. Record the final resolution and external payment/refund reference.

## Provisional decisions requiring launch approval

- Whether blocked users remain in the same future game by default.
- The remedy when kickr requires separation.
- The final appeal window.
- Allowed evidence types and retention periods.
- Who may apply an interim suspension.
- Who owns each active game window and severe incident queue.
- Counsel-approved Community Standards, safety copy, and retention/deletion rules.
