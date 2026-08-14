// Lightweight Deno tests for the server-owned pricing contract.
// Run with: deno test supabase/functions/_shared/pricing.test.ts

import {
  assertEquals,
  assertThrows,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  APPROVED_PRICE_LADDER_CENTS,
  calculatePricingQuote,
  minimumPaidPlayers,
  pricingQuoteMatches,
} from "./pricing.ts";

const referencePolicy = {
  percentageProcessingFeeBps: 290,
  fixedProcessingFeeCents: 30,
  operatingReserveCents: 1_000,
  targetContributionCents: 2_500,
  targetMarginBps: 1_500,
  priceLadderCents: APPROVED_PRICE_LADDER_CENTS,
};

Deno.test("7v7 reference economics at $14.99 use minimum paid attendance", () => {
  const quote = calculatePricingQuote({
    allocatedFieldCostCents: 11_750,
    attendanceCapacity: 14,
    minimumAttendance: 12,
    complimentarySpots: 1,
    proposedPriceCents: 1_499,
    subsidyCents: 0,
    absorbedTaxCents: 0,
    cashHostCompensationCents: 0,
  }, referencePolicy);

  assertEquals(quote.minimumPaidPlayers, 11);
  assertEquals(quote.grossRevenueCents, 16_489);
  assertEquals(quote.estimatedProcessingCents, 808);
  assertEquals(quote.contributionCents, 2_931);
  assertEquals(quote.fullAttendanceContributionCents, 5_782);
  assertEquals(quote.breakEvenPaidPlayers, 9);
  assertEquals(quote.guardrailPassed, true);
});

Deno.test("8v8 reference economics at $14.99 are reproducible from cents", () => {
  const quote = calculatePricingQuote({
    allocatedFieldCostCents: 11_750,
    attendanceCapacity: 16,
    minimumAttendance: 14,
    complimentarySpots: 1,
    proposedPriceCents: 1_499,
    subsidyCents: 0,
    absorbedTaxCents: 0,
    cashHostCompensationCents: 0,
  }, referencePolicy);

  assertEquals(quote.minimumPaidPlayers, 13);
  assertEquals(quote.estimatedProcessingCents, 955);
  assertEquals(quote.contributionCents, 5_782);
});

Deno.test("every approved price is evaluated against both launch rosters", () => {
  const cases = [
    {
      attendanceCapacity: 14,
      minimumAttendance: 12,
      expectedPasses: [false, false, true, true],
    },
    {
      attendanceCapacity: 16,
      minimumAttendance: 14,
      expectedPasses: [true, true, true, true],
    },
  ];

  for (const roster of cases) {
    for (
      const [index, proposedPriceCents] of APPROVED_PRICE_LADDER_CENTS.entries()
    ) {
      const quote = calculatePricingQuote({
        allocatedFieldCostCents: 11_750,
        attendanceCapacity: roster.attendanceCapacity,
        minimumAttendance: roster.minimumAttendance,
        complimentarySpots: 1,
        proposedPriceCents,
        subsidyCents: 0,
        absorbedTaxCents: 0,
        cashHostCompensationCents: 0,
      }, referencePolicy);

      assertEquals(
        quote.grossRevenueCents,
        proposedPriceCents * (roster.minimumAttendance - 1),
      );
      assertEquals(quote.guardrailPassed, roster.expectedPasses[index]);
    }
  }
});

Deno.test("complimentary host counts toward attendance but never paid revenue", () => {
  assertEquals(minimumPaidPlayers(12, 1), 11);
  assertEquals(minimumPaidPlayers(14, 1), 13);
});

Deno.test("raw floor rounds up to the next approved consumer price", () => {
  const quote = calculatePricingQuote({
    allocatedFieldCostCents: 11_750,
    attendanceCapacity: 14,
    minimumAttendance: 12,
    complimentarySpots: 1,
    proposedPriceCents: 1_399,
    subsidyCents: 0,
    absorbedTaxCents: 0,
    cashHostCompensationCents: 0,
  }, referencePolicy);

  assertEquals(quote.floorPriceCents, 1_499);
  assertEquals(quote.guardrailPassed, false);
});

Deno.test("$12.99 is allowed only when economics or funded subsidy clear the floor", () => {
  const unsubsidized = calculatePricingQuote({
    allocatedFieldCostCents: 11_750,
    attendanceCapacity: 14,
    minimumAttendance: 12,
    complimentarySpots: 1,
    proposedPriceCents: 1_299,
    subsidyCents: 0,
    absorbedTaxCents: 0,
    cashHostCompensationCents: 0,
  }, referencePolicy);
  const subsidized = calculatePricingQuote({
    allocatedFieldCostCents: 11_750,
    attendanceCapacity: 14,
    minimumAttendance: 12,
    complimentarySpots: 1,
    proposedPriceCents: 1_299,
    subsidyCents: 2_000,
    absorbedTaxCents: 0,
    cashHostCompensationCents: 0,
  }, referencePolicy);

  assertEquals(unsubsidized.guardrailPassed, false);
  assertEquals(subsidized.guardrailPassed, true);
});

Deno.test("all monetary and basis-point inputs must be safe nonnegative integers", () => {
  assertThrows(() =>
    calculatePricingQuote({
      allocatedFieldCostCents: 11_750.5,
      attendanceCapacity: 14,
      minimumAttendance: 12,
      complimentarySpots: 1,
      proposedPriceCents: 1_499,
      subsidyCents: 0,
      absorbedTaxCents: 0,
      cashHostCompensationCents: 0,
    }, referencePolicy)
  );
});

Deno.test("checkout rejects a stale amount, snapshot, or version", () => {
  const current = { amountCents: 1_499, snapshotId: "snapshot-v2", version: 2 };

  assertEquals(pricingQuoteMatches(current, current), true);
  assertEquals(
    pricingQuoteMatches({ ...current, amountCents: 1_299 }, current),
    false,
  );
  assertEquals(
    pricingQuoteMatches({ ...current, snapshotId: "snapshot-v1" }, current),
    false,
  );
  assertEquals(pricingQuoteMatches({ ...current, version: 1 }, current), false);
});

Deno.test("checkout accepts an uppercase UUID snapshot id from iOS", () => {
  const current = {
    amountCents: 2_299,
    snapshotId: "cc2db1b1-875e-406f-9bca-28d915597263",
    version: 1,
  };
  const fromSwift = {
    ...current,
    snapshotId: "CC2DB1B1-875E-406F-9BCA-28D915597263",
  };

  assertEquals(pricingQuoteMatches(fromSwift, current), true);
  assertEquals(
    pricingQuoteMatches(
      { ...fromSwift, snapshotId: "861227FA-2D7A-4442-83F6-1C43759E7B7F" },
      current,
    ),
    false,
  );
});
