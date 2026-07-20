// Lightweight Deno tests for the pricing math.
// Run with:  deno test supabase/functions/_shared/pricing.test.ts

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { computeAmountCents } from "./pricing.ts";

Deno.test("splits the field fee evenly across the cap", () => {
  assertEquals(computeAmountCents(180, 12), 1500); // $15.00
});

Deno.test("rounds to the nearest cent", () => {
  assertEquals(computeAmountCents(100, 3), 3333); // $33.33
});

Deno.test("free game (zero base price) costs nothing", () => {
  assertEquals(computeAmountCents(0, 12), 0);
});

Deno.test("guards against a zero / missing cap", () => {
  assertEquals(computeAmountCents(180, 0), 0);
});
