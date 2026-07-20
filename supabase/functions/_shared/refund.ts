// Pure refund-tier math shared by leave-paid-match. Dependency-free and
// unit-testable (see refund.test.ts). This is the SERVER-SIDE source of truth for
// how much a leaving player gets back — the client never supplies an amount.
//
// Tiers, in priority order:
//   GRACE — joined within the last 10 min AND kickoff is >2h away → 100%.
//           Powers the "changed my mind" undo on one-tap joins.
//   FULL  — more than 24h before kickoff  → 100%   (MatchGuidance.RefundPolicy)
//   HALF  — more than  2h before kickoff  → 50%
//   NONE  — within 2h of kickoff / after  → 0%
//
// The FULL/HALF/NONE cutoffs mirror MatchGuidance.RefundPolicy exactly: the
// boundary flips on `<`, so exactly at a cutoff you're already in the next
// (less generous) tier.

export type RefundTier = "grace" | "full" | "half" | "none";

export interface RefundComputation {
  tier: RefundTier;
  /** Fraction of the amount paid to return: 1, 0.5, or 0. */
  percent: number;
}

export const GRACE_WINDOW_MS = 10 * 60 * 1000;   // joined this recently…
export const GRACE_MIN_LEAD_MS = 2 * 60 * 60 * 1000; // …and this far from kickoff
export const FULL_CUTOFF_MS = 24 * 60 * 60 * 1000;   // >24h before → full
export const HALF_CUTOFF_MS = 2 * 60 * 60 * 1000;    // >2h before  → half

/**
 * The refund tier for a leave happening `now`, given when the player joined and
 * when the game starts. All inputs are Dates; comparison is in epoch millis.
 */
export function computeRefund(opts: { now: Date; joinedAt: Date; startsAt: Date }): RefundComputation {
  const now = opts.now.getTime();
  const joined = opts.joinedAt.getTime();
  const start = opts.startsAt.getTime();

  // GRACE takes priority: a fresh one-tap join with plenty of lead time is a
  // no-penalty undo, even though the >24h rule would also grant full here.
  if (now - joined <= GRACE_WINDOW_MS && start - now > GRACE_MIN_LEAD_MS) {
    return { tier: "grace", percent: 1 };
  }
  if (now < start - FULL_CUTOFF_MS) return { tier: "full", percent: 1 };
  if (now < start - HALF_CUTOFF_MS) return { tier: "half", percent: 0.5 };
  return { tier: "none", percent: 0 };
}

/** Whole-cent refund for an amount paid and a tier percent. */
export function refundCents(amountCents: number, percent: number): number {
  if (!(amountCents > 0) || !(percent > 0)) return 0;
  return Math.round(amountCents * percent);
}
