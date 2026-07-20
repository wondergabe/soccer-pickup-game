// Lightweight Deno tests for the refund-tier math.
// Run with:  deno test supabase/functions/_shared/refund.test.ts

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { computeRefund, refundCents } from "./refund.ts";

const MIN = 60 * 1000;
const HOUR = 60 * MIN;
const now = new Date("2026-07-15T12:00:00Z");

Deno.test("GRACE: just joined, kickoff far away → full undo", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * MIN),   // joined 3 min ago
    startsAt: new Date(now.getTime() + 5 * HOUR),  // 5h away
  });
  assertEquals(r, { tier: "grace", percent: 1 });
});

Deno.test("GRACE does NOT apply when kickoff is within 2h, even if just joined", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 2 * MIN),
    startsAt: new Date(now.getTime() + 90 * MIN),  // 1.5h → inside half window
  });
  assertEquals(r.tier, "half");
});

Deno.test("FULL: joined long ago, >24h before kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 48 * HOUR),
  });
  assertEquals(r, { tier: "full", percent: 1 });
});

Deno.test("HALF: between 2h and 24h before kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 6 * HOUR),
  });
  assertEquals(r, { tier: "half", percent: 0.5 });
});

Deno.test("NONE: within 2h of kickoff", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 30 * MIN),
  });
  assertEquals(r, { tier: "none", percent: 0 });
});

Deno.test("boundary flips on '<' at exactly 24h → half, not full", () => {
  const r = computeRefund({
    now,
    joinedAt: new Date(now.getTime() - 3 * 24 * HOUR),
    startsAt: new Date(now.getTime() + 24 * HOUR),   // exactly at the full cutoff
  });
  assertEquals(r.tier, "half");
});

Deno.test("refundCents rounds and guards zero", () => {
  assertEquals(refundCents(1500, 1), 1500);
  assertEquals(refundCents(3333, 0.5), 1667);   // 1666.5 → 1667
  assertEquals(refundCents(1500, 0), 0);
  assertEquals(refundCents(0, 1), 0);
});
