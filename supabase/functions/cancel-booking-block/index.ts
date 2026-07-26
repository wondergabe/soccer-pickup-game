// cancel-booking-block
//
// Admin-only coupled cancellation for purchased divisible-field inventory.
// Every linked game is refunded through the normal idempotent Stripe path before
// it is cancelled. Partial refund failures return 207 and remain in the ledger.

import {
  corsHeaders,
  serviceClient,
  stripe,
  userClient,
} from "../_shared/supabase.ts";
import { refundAllConfirmed } from "../_shared/payments.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const { data: auth } = await userClient(authHeader).auth.getUser();
    if (!auth.user) return json({ error: "Not signed in." }, 401);

    const body = await req.json().catch(() => ({}));
    const bookingBlockId = body.booking_block_id ?? body.bookingBlockId;
    const reason = typeof body.reason === "string" ? body.reason.trim() : "";
    if (!bookingBlockId || !reason) {
      return json({ error: "booking_block_id and reason are required." }, 400);
    }

    const admin = serviceClient();
    const { data: profile } = await admin
      .from("profiles")
      .select("is_admin")
      .eq("id", auth.user.id)
      .maybeSingle();
    if (profile?.is_admin !== true) {
      return json({ error: "Administrator access required." }, 403);
    }

    const { data: block, error: blockError } = await admin
      .from("field_booking_blocks")
      .select("id, facility_id, status")
      .eq("id", bookingBlockId)
      .maybeSingle();
    if (blockError) throw blockError;
    if (!block) return json({ error: "Booking block not found." }, 404);

    const { data: allocations, error: allocationsError } = await admin
      .from("match_allocations")
      .select("match_id")
      .eq("booking_block_id", bookingBlockId);
    if (allocationsError) throw allocationsError;

    const results: unknown[] = [];
    let failedCount = 0;
    for (const allocation of allocations ?? []) {
      const summary = await refundAllConfirmed(
        admin,
        stripe,
        allocation.match_id,
      );
      const { error: cancelError } = await admin.rpc("cancel_match_cleanup", {
        p_match_id: allocation.match_id,
        p_reason: reason,
      });
      if (cancelError) throw cancelError;
      await admin.rpc("recompute_match_economics", {
        p_match_id: allocation.match_id,
      });
      failedCount += summary.failedCount;
      results.push({ matchId: allocation.match_id, ...summary });
    }

    const { data: slotAllocations } = await admin
      .from("slot_booking_allocations")
      .select("slot_id")
      .eq("booking_block_id", bookingBlockId);
    const slotIds = (slotAllocations ?? []).map((row) => row.slot_id);
    if (slotIds.length > 0) {
      const { error: slotError } = await admin
        .from("slots")
        .update({ status: "cancelled" })
        .in("id", slotIds);
      if (slotError) throw slotError;
    }
    const { error: updateError } = await admin
      .from("field_booking_blocks")
      .update({ status: "cancelled" })
      .eq("id", bookingBlockId);
    if (updateError) throw updateError;

    await admin.from("pricing_events").insert({
      event_name: "booking_block_cancelled",
      facility_id: block.facility_id,
      booking_block_id: bookingBlockId,
      actor_id: auth.user.id,
      dimensions: {
        linked_match_count: allocations?.length ?? 0,
        refund_failure_count: failedCount,
        reason,
      },
    });

    return json({
      ok: true,
      bookingBlockId,
      linkedMatchCount: allocations?.length ?? 0,
      failedCount,
      results,
    }, failedCount > 0 ? 207 : 200);
  } catch (error) {
    console.error("booking-block cancellation failed", error);
    return json({
      error: String((error as { message?: string })?.message ?? error),
    }, 500);
  }
});

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
