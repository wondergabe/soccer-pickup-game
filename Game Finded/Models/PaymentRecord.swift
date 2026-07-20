//
//  PaymentRecord.swift
//  Game Finded
//
//  A ledger row as shown in PaymentHistoryView: the payment plus just enough of the
//  game (facility name + kickoff) to label it. Decoded from an embedded select that
//  deliberately does NOT pull the full Match (which requires its roster) — only the
//  display fields.
//

import Foundation

struct PaymentRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let amountCents: Int
    let currency: String
    let status: String            // "pending" | "succeeded" | "failed"
    let refundedCents: Int?
    let refundStatus: String?     // "refunded" | "failed" | nil
    let createdAt: Date?
    let match: MatchRef?

    struct MatchRef: Codable, Hashable {
        let slot: SlotRef?
    }
    struct SlotRef: Codable, Hashable {
        let startTime: Date?
        let facility: FacilityRef?
        enum CodingKeys: String, CodingKey { case startTime = "start_time", facility }
    }
    struct FacilityRef: Codable, Hashable {
        let name: String?
    }

    enum CodingKeys: String, CodingKey {
        case id, currency, status, match
        case amountCents = "amount_cents"
        case refundedCents = "refunded_cents"
        case refundStatus = "refund_status"
        case createdAt = "created_at"
    }

    // MARK: - Display

    var facilityName: String { match?.slot?.facility?.name ?? "Pickup game" }
    var date: Date? { match?.slot?.startTime ?? createdAt }
    var amount: Decimal { Decimal(amountCents) / 100 }
    var refunded: Decimal { Decimal(refundedCents ?? 0) / 100 }

    enum Outcome: Equatable {
        case paid
        case refunded(Decimal)
        case failed
    }

    /// Which of the three states this row is in (drives label + color).
    var outcome: Outcome {
        if status == "failed" { return .failed }
        if refundStatus == "refunded" || (refundedCents ?? 0) > 0 { return .refunded(refunded) }
        return .paid
    }

    var statusLabel: String {
        // Routes through the shared CurrencyFormat so there is only one money
        // formatter in the app (same one the insights models use).
        switch outcome {
        case .paid:      "Paid \(CurrencyFormat.string(cents: amountCents, currency: currency))"
        case .refunded:  "Refunded \(CurrencyFormat.string(cents: refundedCents ?? 0, currency: currency))"
        case .failed:    "Payment failed"
        }
    }
}
