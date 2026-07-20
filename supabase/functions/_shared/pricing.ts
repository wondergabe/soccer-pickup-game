// Pure helpers shared by the payment edge functions. Kept dependency-free so
// they're trivially unit-testable (see pricing.test.ts).

/**
 * Per-head join fee in cents, computed server-side from the total field fee.
 * This is the single source of truth for how much a player is charged — the
 * client never sends an amount.
 *
 * @param basePrice  total field fee in dollars (slots.base_price)
 * @param playerCap  max players on the roster (matches.player_cap)
 */
export function computeAmountCents(basePrice: number, playerCap: number): number {
  if (!(basePrice > 0) || !(playerCap > 0)) return 0;
  return Math.round((basePrice / playerCap) * 100);
}
