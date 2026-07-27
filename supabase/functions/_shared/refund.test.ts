// Lightweight Deno tests for the refund-tier math.
// Run with:  deno test supabase/functions/_shared/refund.test.ts

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  computeRefund,
  refundCents,
  remainingRefundCents,
  shouldSkipUnavailableRefund,
} from "./refund.ts";

const MIN = 60 * 1000;
const HOUR = 60 * MIN;
const now = new Date("2026-07-15T12:00:00Z");

Deno.test("GRACE: just joined, kickoff far away → full undo", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * MIN), // joined 3 min ago
    startsAt: new Date(now.getTime() + 48 * HOUR), // 48h away
  });
  assertEquals(r, { tier: "grace", percent: 1 });
});

Deno.test("GRACE does NOT apply when kickoff is within 24h, even if just joined", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 2 * MIN),
    startsAt: new Date(now.getTime() + 12 * HOUR), // same-day → no-refund window
  });
  assertEquals(r.tier, "none");
});

Deno.test("FULL: joined long ago, >24h before kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 48 * HOUR),
  });
  assertEquals(r, { tier: "full", percent: 1 });
});

Deno.test("NONE: between 2h and 24h before kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 6 * HOUR),
  });
  assertEquals(r, { tier: "none", percent: 0 });
});

Deno.test("NONE: within 2h of kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 30 * MIN),
  });
  assertEquals(r, { tier: "none", percent: 0 });
});

Deno.test("boundary flips on '<' at exactly 24h → none, not full", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 24 * HOUR), // exactly at the full cutoff
  });
  assertEquals(r.tier, "none");
});

Deno.test("refundCents rounds and guards zero", () => {
  assertEquals(refundCents(1500, 1), 1500);
  assertEquals(refundCents(3333, 0.5), 1667); // 1666.5 → 1667
  assertEquals(refundCents(1500, 0), 0);
  assertEquals(refundCents(0, 1), 0);
});

Deno.test("remainingRefundCents tops a partial refund up to the full payment", () => {
  assertEquals(remainingRefundCents(1500, 0), 1500);
  assertEquals(remainingRefundCents(1500, 750), 750);
  assertEquals(remainingRefundCents(1500, 1500), 0);
  assertEquals(remainingRefundCents(1500, 2000), 0);
});

Deno.test("unavailable refund respects a completed zero-refund leave", () => {
  assertEquals(
    shouldSkipUnavailableRefund(1500, 0, "2026-07-15T12:00:00Z"),
    true,
  );
  assertEquals(shouldSkipUnavailableRefund(1500, 0, null), false);
  assertEquals(shouldSkipUnavailableRefund(1500, 1500, null), true);
});
