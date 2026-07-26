# Feature 1 pricing deployment

The migration and functions implement server-authoritative, all-in game pricing
for 60-minute 7v7 and 8v8 games. New publication is intentionally fail-closed:
no new match can publish until an administrator activates an approved pricing
policy and configures the slot's purchased block, partition, allocated cost, and
retail plan.

## Decisions required before production activation

Product/finance must record:

- the final minimum contribution cents and contribution-margin basis points;
- who may approve subsidies and the permitted budgets;
- whether the reference 2.9% + $0.30 processing model is still correct;
- whether the $10.00 operating reserve is approved;
- the funded conditions under which $12.99 may be used.

`launch-reference-requires-approval` is seeded **inactive**. Its $25.00 / 15%
guardrail exists only to reproduce automated reference tests; it is not a
business approval.

## Deployment order

1. Back up the database and apply migrations through
   `20260726070000_sustainable_game_pricing.sql`.
2. Create the approved policy with `upsert_pricing_policy(...)`, then activate it
   with `approve_pricing_policy(policy_id, reason)`.
3. For each purchased 60-minute field block, call
   `create_field_booking_block(...)`.
4. Create one open slot per playable partition and call
   `configure_slot_pricing(...)` for each. Allocated costs may sum to less than
   block wholesale cost (the uncovered amount remains visible), but may never
   exceed it. Partition count may never exceed `max_partitions`.
5. Confirm `calculate_match_pricing(...)` returns
   `"guardrail_passed": true` for each slot before allowing a host to claim it.
6. Deploy:

   ```sh
   supabase functions deploy create-join-payment
   supabase functions deploy confirm-join
   supabase functions deploy cancel-booking-block
   supabase functions deploy enforce-min-players --no-verify-jwt
   supabase functions deploy stripe-webhook --no-verify-jwt
   ```

7. Confirm the Stripe webhook subscribes to
   `payment_intent.succeeded`, `payment_intent.payment_failed`,
   `charge.refunded`, and `charge.dispute.created`.
8. Release the iOS build that sends expected snapshot ID, version, and cents.
   Do not deploy the charge-path change ahead of the migration.

## Verification

- Run `deno test supabase/functions/_shared/pricing.test.ts`.
- Confirm no charge code reads `slots.base_price`.
- Create one $14.99 7v7 test game with an $117.50 allocation. The snapshot must
  report 11 minimum paid players, $8.08 estimated processing, and $29.31 modeled
  contribution under the reference processing/reserve inputs.
- Attempt a stale checkout and confirm `create-join-payment` returns HTTP 409
  with `errorCode: PRICE_CHANGED` before creating a hold or PaymentIntent.
- Complete a test payment and confirm the PaymentIntent metadata, payment ledger,
  match row, and snapshot all contain the same amount/version/snapshot ID, and
  that `locked_at` is set.
- Attempt a third allocation on a two-partition block and confirm the database
  rejects it.
- Cancel a test block through `cancel-booking-block` and confirm all linked games
  are cancelled, every succeeded charge is refunded or visibly marked failed,
  and all linked slots are cancelled.
- After a game ends, confirm the hourly job populates
  `match_economics_results` and records modeled-versus-actual variance.

## Existing games

Existing matches and payments receive version-1 legacy snapshots so paid
obligations and refunds remain stable. They are marked `legacy_backfill = true`
and are not represented as having passed the new guardrail. Finance must audit
future legacy games before launch; all newly inserted matches are subject to the
publication trigger.

## Operational caveats

- Hosts can only publish preconfigured 60-minute slots. Unconfigured or 90-minute
  legacy slots fail closed.
- Capacity/minimum are immutable after publication because they are pricing
  inputs.
- A controlled lower-price repricing workflow for already-paid games is not
  enabled. The server refuses direct repricing until product decides whether
  existing buyers receive refunds or credits.
- Additional complimentary spots are not exposed in the initial slice. Adding
  one requires the same versioned repricing/approval workflow.
