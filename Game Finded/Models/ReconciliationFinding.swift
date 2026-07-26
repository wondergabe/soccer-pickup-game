//
//  ReconciliationFinding.swift
//  Game Finded
//
//  Admin-safe projection of a Stripe ↔ Supabase reconciliation exception. The
//  app deliberately does not select player ids, payment ids, or PaymentIntent
//  references; those stay server-side for the operator workflow.
//

import Foundation

struct ReconciliationFinding: Codable, Identifiable, Hashable {
    let id: UUID
    let runDate: String
    let kind: String
    let severity: String
    let stripeAmountCents: Int?
    let ledgerAmountCents: Int?
    let detail: String?
    var resolved: Bool
    let resolutionNote: String?
    let createdAt: Date
    let lastSeenAt: Date

    enum CodingKeys: String, CodingKey {
        case id, kind, severity, detail, resolved
        case runDate = "run_date"
        case stripeAmountCents = "stripe_amount_cents"
        case ledgerAmountCents = "ledger_amount_cents"
        case resolutionNote = "resolution_note"
        case createdAt = "created_at"
        case lastSeenAt = "last_seen_at"
    }

    var title: String {
        switch kind {
        case "recovered": "Reservation recovered"
        case "stripe_without_ledger": "Stripe charge is unrecorded"
        case "missing_reservation": "Paid player is missing"
        case "ledger_missing_intent": "Stripe reference missing"
        case "ledger_without_stripe": "Stripe payment not found"
        case "status_mismatch": "Payment status mismatch"
        case "amount_mismatch": "Charge amount mismatch"
        case "refund_mismatch": "Refund amount mismatch"
        default: "Payment exception"
        }
    }

    var systemImage: String {
        switch kind {
        case "recovered": "checkmark.arrow.trianglehead.counterclockwise"
        case "missing_reservation": "person.crop.circle.badge.exclamationmark"
        case "refund_mismatch": "arrow.uturn.backward.circle.fill"
        case "amount_mismatch": "dollarsign.arrow.circlepath"
        default: "exclamationmark.triangle.fill"
        }
    }

    var amountComparison: String? {
        guard let stripeAmountCents, let ledgerAmountCents else { return nil }
        return "Stripe \(CurrencyFormat.string(cents: stripeAmountCents)) · Ledger \(CurrencyFormat.string(cents: ledgerAmountCents))"
    }

    var isError: Bool { severity == "error" }
}
