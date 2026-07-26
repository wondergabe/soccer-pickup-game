//
//  PaymentService.swift
//  Game Finded
//
//  Apple Pay join fees, end to end:
//    1. Ask `create-join-payment` for a Stripe PaymentIntent (amount read from
//       the immutable server pricing snapshot).
//    2. Present Stripe PaymentSheet — Apple Pay first, card as a fallback.
//    3. On success, `confirm-join` re-verifies the charge and inserts the
//       reservation (a webhook is the backstop if the app dies mid-pay).
//
//  Requires the `stripe-ios` package (product `StripePaymentSheet`). Set the
//  publishable key once at launch via `StripeAPI.defaultPublishableKey`.
//

import Foundation
import Supabase
import UIKit
import StripePaymentSheet

@MainActor
final class PaymentService: PaymentServicing {
    private let client = SupabaseManager.shared.client

    func payAndJoin(matchId: UUID, quote: PaymentQuote, position: String, note: String?) async throws {
        try await payViaSheet(matchId: matchId, quote: quote, position: position, note: note)
    }

    /// Pays for a promoted `pending_payment` spot through the same PaymentSheet path
    /// as a fresh join. The deployed backend flips the existing reservation from
    /// `pending_payment` to `confirmed` when `confirm-join` verifies the charge, so
    /// no separate endpoint is needed here.
    func payForClaim(matchId: UUID, quote: PaymentQuote) async throws {
        try await payViaSheet(matchId: matchId, quote: quote, position: "any", note: nil)
    }

    /// Shared create-intent → PaymentSheet → confirm-join flow.
    private func payViaSheet(matchId: UUID, quote: PaymentQuote, position: String, note: String?) async throws {
        // 1. Server creates the PaymentIntent for the per-head fee. A per-attempt
        //    nonce makes intent creation idempotent (match + player + nonce), so a
        //    retried attempt reuses the same intent instead of spawning duplicates.
        let intent: CreatePaymentResponse
        do {
            intent = try await client.functions.invoke(
                "create-join-payment",
                options: FunctionInvokeOptions(
                    body: CreatePaymentRequest(
                        matchId: matchId.uuidString,
                        expectedPriceCents: quote.amountCents,
                        expectedPricingSnapshotId: quote.snapshotId.uuidString,
                        expectedPricingVersion: quote.version,
                        position: position,
                        note: note,
                        attemptNonce: UUID().uuidString
                    )
                )
            )
        } catch {
            if let functionsError = error as? FunctionsError,
               case let .httpError(_, data) = functionsError,
               let payload = try? JSONDecoder().decode(FunctionErrorResponse.self, from: data),
               payload.errorCode == "PRICE_CHANGED" {
                throw PaymentError.priceChanged
            }
            let message = error.localizedDescription.lowercased()
            if message.contains("price_changed") || message.contains("price changed") {
                throw PaymentError.priceChanged
            }
            throw error
        }
        guard let clientSecret = intent.clientSecret, let paymentIntentId = intent.paymentIntentId else {
            throw PaymentError.failed("This game is free — no payment needed.")
        }
        guard
            intent.amountCents == quote.amountCents,
            intent.pricingSnapshotId == quote.snapshotId,
            intent.pricingVersion == quote.version
        else {
            throw PaymentError.priceChanged
        }

        // 2. Present Apple Pay / card sheet.
        try await presentPaymentSheet(clientSecret: clientSecret)

        // 3. Server verifies the charge and creates/confirms the reservation. No body
        //    needed back, so this resolves to the Void `invoke` overload.
        try await client.functions.invoke(
            "confirm-join",
            options: FunctionInvokeOptions(body: ConfirmJoinRequest(paymentIntentId: paymentIntentId))
        )
    }

    // MARK: - Leaving / refunds

    func previewRefund(matchId: UUID) async throws -> (amount: Decimal, tier: RefundTier) {
        let response: LeaveResponse = try await client.functions.invoke(
            "leave-paid-match",
            options: FunctionInvokeOptions(body: LeaveRequest(match_id: matchId.uuidString, preview: true))
        )
        return (amount: Self.dollars(response.refundCents ?? 0), tier: response.tier ?? .none)
    }

    func leavePaidMatch(matchId: UUID) async throws -> Decimal {
        let response: LeaveResponse = try await client.functions.invoke(
            "leave-paid-match",
            options: FunctionInvokeOptions(body: LeaveRequest(match_id: matchId.uuidString, preview: false))
        )
        return Self.dollars(response.refundCents ?? 0)
    }

    /// Whole cents → a dollars `Decimal` (exact, no binary-float drift).
    private static func dollars(_ cents: Int) -> Decimal {
        Decimal(cents) / 100
    }

    // MARK: - Kill-switch & history

    func paymentsEnabled() async -> Bool {
        struct Row: Decodable { let bool_value: Bool? }
        let rows: [Row]? = try? await client
            .from("app_settings")
            .select("bool_value")
            .eq("key", value: "payments_enabled")
            .limit(1)
            .execute()
            .value
        // Fail open: a read hiccup shouldn't strand a paying player.
        return rows?.first?.bool_value ?? true
    }

    func fetchPaymentHistory() async throws -> [PaymentRecord] {
        let userId = try await client.auth.session.user.id
        return try await client
            .from("payments")
            .select("id, amount_cents, currency, status, refunded_cents, refund_status, created_at, match:matches(slot:slots(start_time, facility:facilities(name)))")
            .eq("player_id", value: userId)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - PaymentSheet presentation

    /// Presents the Apple Pay / card sheet for a client secret, translating the
    /// result into `PaymentError` (`.cancelled` is benign).
    private func presentPaymentSheet(clientSecret: String) async throws {
        var config = PaymentSheet.Configuration()
        config.merchantDisplayName = StripeConfig.merchantDisplayName
        config.applePay = .init(
            merchantId: StripeConfig.merchantId,
            merchantCountryCode: StripeConfig.merchantCountryCode
        )
        let sheet = PaymentSheet(paymentIntentClientSecret: clientSecret, configuration: config)

        guard let presenter = Self.topViewController() else {
            throw PaymentError.failed("Couldn't present Apple Pay.")
        }

        let result = await withCheckedContinuation { continuation in
            sheet.present(from: presenter) { continuation.resume(returning: $0) }
        }

        switch result {
        case .canceled:
            throw PaymentError.cancelled
        case .failed(let error):
            throw PaymentError.failed(error.localizedDescription)
        case .completed:
            break
        }
    }

    // MARK: - Presentation

    /// The top-most view controller to present the payment sheet from.
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    // MARK: - Wire payloads

    private struct CreatePaymentRequest: Encodable {
        let matchId: String
        let expectedPriceCents: Int
        let expectedPricingSnapshotId: String
        let expectedPricingVersion: Int
        let position: String
        let note: String?
        let attemptNonce: String
    }

    private struct CreatePaymentResponse: Decodable {
        let clientSecret: String?
        let paymentIntentId: String?
        let amountCents: Int?
        let pricingSnapshotId: UUID?
        let pricingVersion: Int?
        let free: Bool?
    }

    private struct FunctionErrorResponse: Decodable {
        let errorCode: String?
    }

    private struct ConfirmJoinRequest: Encodable {
        let paymentIntentId: String
    }

    private struct LeaveRequest: Encodable {
        let match_id: String
        let preview: Bool
    }

    private struct LeaveResponse: Decodable {
        let tier: RefundTier?
        let refundCents: Int?
        let amountCents: Int?
    }
}
