export const RECONCILIATION_LOOKBACK_DAYS = 45;

export interface ReconciliationWindow {
  runDate: string;
  start: Date;
  end: Date;
  lookbackStart: Date;
}

/**
 * Returns the UTC day being reconciled plus the rolling ledger lookback used to
 * catch refunds that happen days after the original charge.
 */
export function reconciliationWindow(
  requestedDate: unknown,
  now = new Date(),
): ReconciliationWindow {
  const runDate = requestedDate == null
    ? utcDateString(
      new Date(Date.UTC(
        now.getUTCFullYear(),
        now.getUTCMonth(),
        now.getUTCDate() - 1,
      )),
    )
    : validateDateString(requestedDate);

  const start = new Date(`${runDate}T00:00:00.000Z`);
  const end = new Date(start.getTime() + 24 * 60 * 60 * 1_000);
  const lookbackStart = new Date(
    start.getTime() - RECONCILIATION_LOOKBACK_DAYS * 24 * 60 * 60 * 1_000,
  );
  return { runDate, start, end, lookbackStart };
}

export function findingDedupeKey(
  kind: string,
  paymentIntentId?: string | null,
  ledgerPaymentId?: string | null,
): string {
  const subject = paymentIntentId ||
    (ledgerPaymentId ? `ledger:${ledgerPaymentId}` : "unknown");
  return `${kind}:${subject}`;
}

export function amountsDiffer(
  stripeAmountCents: unknown,
  ledgerAmountCents: unknown,
): boolean {
  return Number(stripeAmountCents ?? 0) !== Number(ledgerAmountCents ?? 0);
}

export function isMissingStripeResource(error: unknown): boolean {
  const candidate = error as {
    code?: unknown;
    statusCode?: unknown;
    raw?: { code?: unknown };
  };
  return candidate?.code === "resource_missing" ||
    candidate?.raw?.code === "resource_missing" ||
    candidate?.statusCode === 404;
}

function validateDateString(value: unknown): string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new Error("date must use YYYY-MM-DD");
  }
  const parsed = new Date(`${value}T00:00:00.000Z`);
  if (Number.isNaN(parsed.getTime()) || utcDateString(parsed) !== value) {
    throw new Error("date must be a real calendar day");
  }
  return value;
}

function utcDateString(date: Date): string {
  return date.toISOString().slice(0, 10);
}
