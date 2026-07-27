import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  amountsDiffer,
  findingDedupeKey,
  isMissingStripeResource,
  RECONCILIATION_LOOKBACK_DAYS,
  reconciliationWindow,
} from "./reconciliation.ts";

Deno.test("defaults to the previous UTC day", () => {
  const window = reconciliationWindow(
    undefined,
    new Date("2026-07-26T00:03:00Z"),
  );
  assertEquals(window.runDate, "2026-07-25");
  assertEquals(window.start.toISOString(), "2026-07-25T00:00:00.000Z");
  assertEquals(window.end.toISOString(), "2026-07-26T00:00:00.000Z");
});

Deno.test("manual date is deterministic and includes the refund lookback", () => {
  const window = reconciliationWindow("2026-07-10");
  assertEquals(window.runDate, "2026-07-10");
  assertEquals(
    window.lookbackStart.getTime(),
    window.start.getTime() - RECONCILIATION_LOOKBACK_DAYS * 86_400_000,
  );
});

Deno.test("rejects malformed and impossible dates", () => {
  assertThrows(() => reconciliationWindow("07/10/2026"));
  assertThrows(() => reconciliationWindow("2026-02-30"));
});

Deno.test("dedupe key falls back to the ledger id", () => {
  assertEquals(
    findingDedupeKey("ledger_missing_intent", null, "payment-1"),
    "ledger_missing_intent:ledger:payment-1",
  );
});

Deno.test("amount comparison normalizes numeric inputs", () => {
  assertEquals(amountsDiffer(2_500, "2500"), false);
  assertEquals(amountsDiffer(2_500, 2_499), true);
});

Deno.test("only a real Stripe 404 is classified as a missing resource", () => {
  assertEquals(isMissingStripeResource({ code: "resource_missing" }), true);
  assertEquals(isMissingStripeResource({ statusCode: 404 }), true);
  assertEquals(isMissingStripeResource({ code: "rate_limit" }), false);
  assertEquals(
    isMissingStripeResource(new Error("network unavailable")),
    false,
  );
});
