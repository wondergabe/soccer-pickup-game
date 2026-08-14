// Pure, integer-cent helpers shared by pricing RPC parity tests and payment Edge
// Functions. Wholesale cost is deliberately absent from the charge API: a player
// is charged only the immutable retail price stored on the match snapshot.

export const APPROVED_PRICE_LADDER_CENTS = [
  1_299,
  1_399,
  1_499,
  1_599,
] as const;

export interface PricingInputs {
  allocatedFieldCostCents: number;
  attendanceCapacity: number;
  minimumAttendance: number;
  complimentarySpots: number;
  proposedPriceCents: number;
  subsidyCents: number;
  absorbedTaxCents: number;
  cashHostCompensationCents: number;
}

export interface PricingPolicy {
  percentageProcessingFeeBps: number;
  fixedProcessingFeeCents: number;
  operatingReserveCents: number;
  targetContributionCents: number;
  targetMarginBps: number;
  priceLadderCents: readonly number[];
}

export interface PricingQuote {
  minimumPaidPlayers: number;
  grossRevenueCents: number;
  subsidyRevenueCents: number;
  estimatedProcessingCents: number;
  contributionCents: number;
  contributionMarginBps: number;
  fullAttendanceContributionCents: number;
  breakEvenPaidPlayers: number | null;
  maximumAffordableDiscountCents: number;
  floorPriceCents: number | null;
  guardrailPassed: boolean;
  reasons: string[];
}

export interface PricingQuoteIdentity {
  amountCents: number;
  snapshotId: string;
  version: number;
}

export function pricingQuoteMatches(
  expected: PricingQuoteIdentity,
  current: PricingQuoteIdentity,
): boolean {
  return expected.amountCents === current.amountCents &&
    sameSnapshotId(expected.snapshotId, current.snapshotId) &&
    expected.version === current.version;
}

/// Snapshot ids are UUIDs, and a UUID's canonical text form is case-insensitive:
/// Postgres renders it lowercase while Foundation's `UUID.uuidString` renders it
/// uppercase. Comparing the raw strings rejects every iOS checkout as stale, so
/// fold case before comparing.
function sameSnapshotId(expected: string, current: string): boolean {
  return expected.toLowerCase() === current.toLowerCase();
}

export function minimumPaidPlayers(
  minimumAttendance: number,
  complimentarySpots: number,
): number {
  assertNonnegativeInteger("minimumAttendance", minimumAttendance);
  assertNonnegativeInteger("complimentarySpots", complimentarySpots);
  if (complimentarySpots > minimumAttendance) {
    throw new Error("complimentarySpots cannot exceed minimumAttendance.");
  }
  return minimumAttendance - complimentarySpots;
}

export function estimatedProcessingCents(
  priceCents: number,
  paidPlayers: number,
  percentageFeeBps: number,
  fixedFeeCents: number,
): number {
  [
    ["priceCents", priceCents],
    ["paidPlayers", paidPlayers],
    ["percentageFeeBps", percentageFeeBps],
    ["fixedFeeCents", fixedFeeCents],
  ].forEach(([name, value]) =>
    assertNonnegativeInteger(String(name), Number(value))
  );

  const grossCents = priceCents * paidPlayers;
  return Math.round((grossCents * percentageFeeBps) / 10_000) +
    fixedFeeCents * paidPlayers;
}

export function calculatePricingQuote(
  inputs: PricingInputs,
  policy: PricingPolicy,
): PricingQuote {
  validate(inputs, policy);
  const paidPlayers = minimumPaidPlayers(
    inputs.minimumAttendance,
    inputs.complimentarySpots,
  );
  if (paidPlayers === 0) {
    throw new Error("A paid game must have at least one minimum paid player.");
  }

  const floorPriceCents =
    policy.priceLadderCents.find((price) =>
      outcome(price, paidPlayers, inputs, policy).passes
    ) ?? null;
  const proposed = outcome(
    inputs.proposedPriceCents,
    paidPlayers,
    inputs,
    policy,
  );
  const fullAttendance = outcome(
    inputs.proposedPriceCents,
    inputs.attendanceCapacity - inputs.complimentarySpots,
    inputs,
    policy,
  );
  let breakEvenPaidPlayers: number | null = null;
  for (
    let paidPlayerCount = 1;
    paidPlayerCount <= inputs.attendanceCapacity - inputs.complimentarySpots;
    paidPlayerCount += 1
  ) {
    if (
      outcome(inputs.proposedPriceCents, paidPlayerCount, inputs, policy)
        .contributionCents >= 0
    ) {
      breakEvenPaidPlayers = paidPlayerCount;
      break;
    }
  }
  const reasons: string[] = [];

  if (!policy.priceLadderCents.includes(inputs.proposedPriceCents)) {
    reasons.push("Proposed price is not on the approved price ladder.");
  }
  if (proposed.contributionCents < policy.targetContributionCents) {
    reasons.push("Contribution is below the configured dollar floor.");
  }
  if (!proposed.marginPasses) {
    reasons.push(
      "Contribution margin is below the configured percentage floor.",
    );
  }
  if (floorPriceCents === null) {
    reasons.push("No approved price clears the configured guardrail.");
  }

  return {
    minimumPaidPlayers: paidPlayers,
    grossRevenueCents: proposed.grossRevenueCents,
    subsidyRevenueCents: inputs.subsidyCents,
    estimatedProcessingCents: proposed.processingCents,
    contributionCents: proposed.contributionCents,
    contributionMarginBps: proposed.contributionMarginBps,
    fullAttendanceContributionCents: fullAttendance.contributionCents,
    breakEvenPaidPlayers,
    maximumAffordableDiscountCents: floorPriceCents === null
      ? 0
      : Math.max(0, inputs.proposedPriceCents - floorPriceCents),
    floorPriceCents,
    guardrailPassed: reasons.length === 0,
    reasons,
  };
}

function outcome(
  priceCents: number,
  paidPlayers: number,
  inputs: PricingInputs,
  policy: PricingPolicy,
) {
  const grossRevenueCents = priceCents * paidPlayers;
  const processingCents = estimatedProcessingCents(
    priceCents,
    paidPlayers,
    policy.percentageProcessingFeeBps,
    policy.fixedProcessingFeeCents,
  );
  const recognizedRevenueCents = grossRevenueCents + inputs.subsidyCents;
  const contributionCents = recognizedRevenueCents -
    processingCents -
    inputs.allocatedFieldCostCents -
    policy.operatingReserveCents -
    inputs.absorbedTaxCents -
    inputs.cashHostCompensationCents;
  const contributionMarginBps = recognizedRevenueCents > 0
    ? Math.floor((contributionCents * 10_000) / recognizedRevenueCents)
    : 0;
  const marginPasses = contributionCents * 10_000 >=
    policy.targetMarginBps * recognizedRevenueCents;

  return {
    grossRevenueCents,
    processingCents,
    contributionCents,
    contributionMarginBps,
    marginPasses,
    passes: contributionCents >= policy.targetContributionCents && marginPasses,
  };
}

function validate(inputs: PricingInputs, policy: PricingPolicy): void {
  Object.entries(inputs).forEach(([name, value]) =>
    assertNonnegativeInteger(name, value)
  );
  Object.entries(policy)
    .filter(([name]) => name !== "priceLadderCents")
    .forEach(([name, value]) => assertNonnegativeInteger(name, Number(value)));
  if (inputs.minimumAttendance > inputs.attendanceCapacity) {
    throw new Error("minimumAttendance cannot exceed attendanceCapacity.");
  }
  if (inputs.complimentarySpots > inputs.attendanceCapacity) {
    throw new Error("complimentarySpots cannot exceed attendanceCapacity.");
  }
  if (
    policy.percentageProcessingFeeBps >= 10_000 ||
    policy.targetMarginBps >= 10_000
  ) {
    throw new Error("Basis-point rates must be less than 10000.");
  }
  if (policy.priceLadderCents.length === 0) {
    throw new Error("priceLadderCents cannot be empty.");
  }
  policy.priceLadderCents.forEach((price) =>
    assertNonnegativeInteger("priceLadderCents", price)
  );
  for (let i = 1; i < policy.priceLadderCents.length; i += 1) {
    if (policy.priceLadderCents[i] <= policy.priceLadderCents[i - 1]) {
      throw new Error("priceLadderCents must be strictly increasing.");
    }
  }
}

function assertNonnegativeInteger(name: string, value: number): void {
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new Error(`${name} must be a nonnegative safe integer.`);
  }
}
