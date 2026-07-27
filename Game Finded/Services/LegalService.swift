//
//  LegalService.swift
//  Game Finded
//
//  Records signup acceptance for the documents bundled in the app and performs
//  immediate self-service account deletion. Document display itself is local.
//

import Foundation
import Supabase

struct LegalService: LegalServicing {
    private let client = SupabaseManager.shared.client

    func fetchAcceptances() async throws -> [TermsAcceptance] {
        try await client
            .from("terms_acceptances")
            .select("id, user_id, document, version, accepted_at, platform")
            .order("accepted_at", ascending: false)
            .execute()
            .value
    }

    func recordSignupAcceptance() async throws {
        for document in SignupConsent.documents {
            try await client
                .rpc(
                    "record_terms_acceptance",
                    params: AcceptanceParams(
                        p_document: document.rawValue,
                        p_version: document.version,
                        p_platform: "ios"
                    )
                )
                .execute()
        }
    }

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy {
        .init(
            deletionSummary: "Your kickr profile, account access, preferences, device registrations, and other directly associated personal information are removed or de-identified.",
            retentionSummary: "Financial, dispute, fraud-prevention, and safety records may be retained in a de-identified form when required for legal, accounting, or service-integrity purposes.",
            reservationSummary: "Future games you host are cancelled and their players receive full refunds. Your own future reservations are cancelled under the Refund Policy.",
            completionTiming: "Account access is disabled immediately. Bank refunds generally appear within 5–10 business days, and deleted data may remain in encrypted backups for up to 30 days."
        )
    }

    func deleteAccount() async throws {
        try await client.functions.invoke("delete-account")
    }

    private struct AcceptanceParams: Encodable {
        let p_document: String
        let p_version: String
        let p_platform: String
    }
}
