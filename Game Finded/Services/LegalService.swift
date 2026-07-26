//
//  LegalService.swift
//  Game Finded
//
//  Records signup acceptance for the documents bundled in the app and handles
//  account-deletion requests. Document display itself is entirely local.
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
            deletionSummary: "Your kickr profile and directly associated personal information are deleted.",
            retentionSummary: "Payment, fraud-prevention, dispute, and safety records may be retained when needed to operate the service.",
            reservationSummary: "Future paid reservations must be cancelled or completed before deletion can finish.",
            completionTiming: "You can track the request status on this screen."
        )
    }

    func fetchAccountDeletionRequest() async throws -> AccountDeletionRequest? {
        let rows: [AccountDeletionRequest] = try await client
            .from("account_deletion_requests")
            .select("id, status, requested_at, updated_at, user_visible_status")
            .order("requested_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func requestAccountDeletion() async throws -> AccountDeletionRequest {
        try await client
            .rpc("request_account_deletion")
            .execute()
            .value
    }

    private struct AcceptanceParams: Encodable {
        let p_document: String
        let p_version: String
        let p_platform: String
    }
}
