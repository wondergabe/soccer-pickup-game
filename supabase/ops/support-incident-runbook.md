# kickr support and game-day incident runbook

Status: implementation handoff. This document defines the required operating
procedure; it does not state that a queue is staffed today.

## Launch activation gate

Do not enable paid public games until all of these have an accountable person,
backup, and tested contact route in the private operations roster:

- Active-game support owner for every scheduled game window.
- Senior support escalation owner.
- Safety escalation owner authorized to apply a temporary hold.
- Finance/refund owner with Stripe access.
- Facility contact and backup contact for every active venue.
- Engineering owner for stuck notifications, remedy requests, and queue failures.

The public app intentionally makes no response-time or 24/7-monitoring promise.
The S0-S4 timestamps are internal targets. If kickr staffs only selected hours,
the game inventory must stay inside those staffed windows.

## Queue ownership and handoff

1. At shift start, open Support operations and review S0, S1, overdue, and
   unassigned cases in that order.
2. Assign every active-game case to one named operator. Assignment creates an
   immutable event.
3. Review `support_stuck_urgent_cases`, failed
   `support_escalation_outbox` rows, failed `support_remedy_requests`, and failed
   `push_notification_outbox` rows.
4. At shift handoff, the outgoing owner sends the incoming owner the case
   numbers, current action, next deadline, external contacts already attempted,
   and any safety/privacy restrictions. Do not copy allegations into ordinary
   chat or analytics.
5. At shift end, no S0/S1 case may be left merely “in progress” without a named
   owner and next action.

Suggested internal targets configured by the migration:

| Severity | First-response clock | Resolution-review clock |
|---|---:|---:|
| S0 | 5 minutes | 1 hour |
| S1 | 15 minutes | 4 hours |
| S2 | 4 hours | 2 days |
| S3 | 1 day | 5 days |
| S4 | 3 days | 10 days |

These clocks are operational alerts, not public guarantees.

## Universal intake procedure

1. Read the case description and attached game/payment identifiers.
2. For any immediate-danger indicator, confirm that the reporter has seen
   emergency guidance. kickr does not dispatch emergency responders.
3. Assign the case, validate severity, and correct routing.
4. Use internal notes for investigation and requester-visible messages for
   communication. Never place internal notes or allegations in a push message.
5. Contact only people required to solve the incident. Do not require a reporter
   to confront or contact a reported person.
6. Record every contact attempt, remedy request, assignment, status change, and
   escalation as a case event.
7. Before resolving, send a requester-visible resolution summary. The server
   rejects a resolve action without one.
8. Close only after resolution; reopened cases return to the active queue during
   the configured reopen window.

## Facility closed or inaccessible

1. Confirm facility, field, kickoff, and access instructions from the linked
   match.
2. Contact the facility's private primary contact, then backup.
3. Notify the host and roster using the approved operational notification path.
4. Establish a short, explicit access decision time based on remaining playable
   time; record it in an internal note.
5. If access cannot be restored, request `cancel_game` and `policy_refund`
   remedies. Do not manually edit payment or reservation rows.
6. Record the facility root cause and review future inventory with the same
   dependency.

## Host absent

1. Attempt the host through the verified contact route.
2. Check whether an already-approved backup host is present.
3. Never appoint an unapproved attendee as host through support.
4. If the game cannot safely proceed, request game cancellation and policy
   refunds.
5. Record a host reliability follow-up. Repeated absence belongs in the host
   review workflow, not an ad hoc support punishment.

## Incorrect field assignment or double booking

1. Confirm the purchased block, partition, facility, and both kickoff times.
2. Contact the facility manager.
3. Keep separate kickr rosters separate; do not merge or move players silently.
4. Offer relocation only with unambiguous directions and explicit acceptance
   where a material game detail changes.
5. If meaningful game time is lost, use only the counsel-approved
   early-stoppage remedy. That remedy is an unresolved launch decision.
6. Record whether the cause was facility inventory or kickr allocation.

## Injury or medical event

1. Direct the user to 911 or the appropriate local emergency service when urgent.
   Do not give medical advice.
2. Record time, location, whether someone was injured, and whether emergency
   services were contacted. Do not solicit a diagnosis or medical records.
3. Preserve relevant host notes/evidence and assign the safety owner.
4. Do not admit liability or promise insurance coverage.
5. Follow the counsel- and insurer-approved external notification procedure once
   that procedure is signed off in the private operations roster.

## Harassment, discrimination, or threat

1. Confirm the reporter is currently safe.
2. Protect the reporter's identity and private evidence.
3. Escalate to Trust & Safety. A durable
   `support_escalation_outbox` row is created automatically for safety categories.
4. An authorized safety moderator decides whether a temporary restriction is
   warranted. Ordinary support agents cannot promote a case to S0/S1 or impose a
   restriction.
5. If separation affects a paid future booking, create an explicit transfer or
   refund review. Blocking/reporting alone must not silently delete the booking.
6. Give the reporter only an appropriate, non-confidential outcome summary.

## Payment and remedy procedure

Support agents must not edit `payments`, reservations, or Stripe directly.

1. Link the player's own payment while creating the case; the RPC rejects
   another player's payment identifier.
2. Use `request_support_remedy` for policy refunds, exception refunds, goodwill
   credits, cancellations, or reconciliation review.
3. The RPC checks staff role and configured credit limits and records an
   append-only financial-remedy event.
4. The remedy remains `requested` until the payment/remedy executor performs the
   Stripe/game action idempotently and writes its external reference.
5. A failed remedy stays visible for retry/reconciliation. Never mark a case
   resolved merely because the request was queued.

### Required executor handoff

Before launch, deploy a service-role Edge Function/worker that claims
`support_remedy_requests`, invokes the existing Stripe refund and match
cancellation primitives, and records `completed` or `failed`. It must reuse the
request's `idempotency_key`. The current migration intentionally creates no
client-side path that can mutate financial records.

## Moderation bridge handoff

Safety intake is durable even if the moderation client deploys separately:

- Every safety category creates one `support_escalation_outbox` row.
- The shipped iOS safety flow uses Feature 4's `submit_safety_report`, which
  creates the shared case and private moderation report atomically, then marks
  the outbox row `linked`.
- A worker or owned manual queue must still claim pending rows created by
  email/imported/internal or legacy generic support intake, create/link one
  private moderation report, write `moderation_report_id`, and set status to
  `linked`.
- Subjects must never receive the support case, reporter identity, or evidence.
- Failed links remain visible and retryable.

Do not call the integration complete while pending/failed escalation rows lack an
owned worker or manual queue.

## Attachments

The `case-attachments` bucket is private, limited to 10 MB, and currently accepts
JPEG, PNG, HEIC, and PDF. Requesters may upload only below their own case UUID;
they have no broad list/read policy. Operators may read only while their support
role is active.

The iOS picker is intentionally not enabled until operations/legal approve:

- final allowed evidence types;
- retention periods and legal-hold behavior;
- malware/scanning vendor and failure behavior;
- whether requester download/deletion is required.

After approval, upload to `<case-id>/<upload-uuid>/<sanitized-file-name>`, call
`register_case_attachment`, and do not display it to staff until scan status is
`clean`.

## Privacy and communications

- Never put category, allegation, severity, reporter identity, medical details,
  or internal outcome on the lock screen. The shipped push says only that a case
  has an update.
- Never share internal notes through requester APIs.
- Do not expose full card data or Stripe secrets.
- Account deletion may null the auth reference, but payment, safety, dispute, or
  legal-hold records follow the approved retention policy. `retention_until`
  remains unset until that policy is approved; do not run a deletion job without
  the documented schedule and legal-hold exclusions.
- Analytics may use category, facility, host, timing, and remedy cost only at the
  authorized aggregation level; never send allegations or attachment content.

## Deployment and verification

1. Review the migration together with the Feature 4 migration so table/function
   names for the moderation bridge agree.
2. Apply migrations with `supabase db push`.
3. Grant roles through `admin_set_support_role`; do not grant table access.
4. Deploy/activate the existing push dispatcher and the required remedy and
   moderation-bridge workers.
5. Assign private roster owners and supported hours.
6. Test with two ordinary users and one operator:
   - requester A can create/list/read their own case;
   - requester B receives “Case not found” for A's case;
   - neither requester can select base tables or internal events;
   - a direct case duplicate returns the same case number;
   - S0 creates incident and escalation rows;
   - an internal note never appears in `get_my_support_case`;
   - a requester-visible operator message creates neutral push outbox content;
   - an unprivileged user cannot call queue/operation/remedy RPCs;
   - event update/delete raises “Case events are append-only”;
   - attachment objects cannot be listed or read by a requester.
7. Run a tabletop for each game-day procedure before the first paid beta.

## Decisions still required before launch

- Named support, safety, finance, engineering, and backup owners.
- Supported/staffed hours and the inventory policy outside those hours.
- Approved early-stoppage remedy.
- Final retention/deletion and legal-hold periods.
- Attachment evidence/scanning policy.
- Who may apply an interim safety suspension.
- The Feature 4 moderation-link worker owner.
- The remedy executor owner and Stripe permissions.
- Counsel-approved emergency, insurance, and external-notification language.
