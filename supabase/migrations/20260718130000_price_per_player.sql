-- Step 2 (additive slice): matches.price_per_player in integer CENTS.
--
-- MONEY-UNIT DECISION: integer cents end-to-end. The payments ledger is already
-- integer (payments.amount_cents / refunded_cents), so cents is the existing unit of
-- truth; the float-DOLLAR columns are the outliers. price_per_player decouples the
-- player's retail charge from the wholesale slot cost (slots.base_price).
--
-- WHAT THIS DOES NOT DO (deliberately): it does NOT convert the legacy float-dollar
-- columns slots.base_price / fields.default_price / availability_rules.price. The
-- shipped iOS binary reads those as Decimal dollars and computes
--   perHeadFee = base_price / player_cap
-- and the charge path computeAmountCents(basePrice, playerCap) does the same. Changing
-- their type/units now would corrupt live pricing under old clients. That conversion
-- is GATED to the coordinated iOS release (reconciliation doc Step 6), together with
-- repointing create-join-payment to read price_per_player.
--
-- BACKWARD-COMPATIBLE: price_per_player is nullable and unread by the shipped app.
-- host_match (which doesn't set it) keeps working; the backfill gives every existing
-- match the SAME per-head amount it is charged today, so nothing regresses when the
-- charge path is later repointed.

-- 1. The column: integer cents, nullable, non-negative.
alter table public.matches
  add column if not exists price_per_player integer
  check (price_per_player is null or price_per_player >= 0);

-- 2. Backfill = exactly what the charge path computes today:
--    computeAmountCents(basePrice, playerCap) = Math.round((basePrice / playerCap) * 100),
--    and 0 when basePrice <= 0 or playerCap <= 0 (free / degenerate).
--    Cast to numeric before round() so it rounds half-away-from-zero (== JS Math.round
--    for positive money); round(double precision) would use banker's rounding.
update public.matches m
   set price_per_player = case
         when s.base_price > 0 and m.player_cap > 0
             then round((s.base_price / m.player_cap * 100)::numeric)::int
         else 0
       end
  from public.slots s
 where s.id = m.slot_id
   and m.price_per_player is null;
