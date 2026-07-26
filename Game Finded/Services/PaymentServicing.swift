//
//  PaymentServicing.swift
//  Game Finded
//
//  Contract for charging a player's per-head join fee via Apple Pay. Concrete
//  implementation wraps Stripe PaymentSheet + the Supabase payment functions;
//  tests inject a mock. Kept free of Stripe types so the protocol (and the view
//  model that depends on it) compiles without the SDK.
//

import Foundation

/// Errors surfaced by the payment flow. `.cancelled` is a benign user dismissal
/// (no error alert); everything else is a real failure.
enum PaymentError: Error, Equatable {
    case cancelled
    case priceChanged
    case failed(String)
}

/// The exact server snapshot the player most recently saw. The charge endpoint
/// compares all three values before creating a PaymentIntent.
struct PaymentQuote: Equatable {
    let amountCents: Int
    let snapshotId: UUID
    let version: Int

    init?(match: Match) {
        guard
            let amountCents = match.pricePerPlayerCents,
            let snapshotId = match.pricingSnapshotId,
            let version = match.pricingVersion
        else { return nil }
        self.amountCents = amountCents
        self.snapshotId = snapshotId
        self.version = version
    }
}

/// The refund tier the server computed for a leave. Mirrors the edge function's
/// `_shared/refund.ts` vocabulary (grace / full / none).
enum RefundTier: String, Decodable, Equatable {
    case grace
    case full
    case none
}

protocol PaymentServicing {
    /// Presents Apple Pay (with a card fallback) for the game's per-head fee,
    /// then has the server verify the charge and create the reservation.
    /// Throws `PaymentError.cancelled` if the player dismisses the sheet.
    func payAndJoin(matchId: UUID, quote: PaymentQuote, position: String, note: String?) async throws

    /// Server-computed refund the player would receive for leaving now, plus which
    /// tier applied — for the confirmation dialog / undo affordance. Reads only.
    func previewRefund(matchId: UUID) async throws -> (amount: Decimal, tier: RefundTier)

    /// Executes the leave: refunds per the server-computed tier and removes the
    /// reservation. Returns the refunded amount.
    func leavePaidMatch(matchId: UUID) async throws -> Decimal

    /// Pays for a promoted `pending_payment` spot via the Apple Pay / PaymentSheet
    /// path, flipping it to confirmed. Throws `PaymentError.cancelled` on dismissal.
    func payForClaim(matchId: UUID, quote: PaymentQuote) async throws

    /// Remote kill-switch: whether paid joins are currently enabled. Defaults to true
    /// on any read failure so a transient error never blocks joining.
    func paymentsEnabled() async -> Bool

    /// The signed-in player's payment history, most recent first (PaymentHistoryView).
    func fetchPaymentHistory() async throws -> [PaymentRecord]
}
