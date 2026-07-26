//
//  LegalService.swift
//  Game Finded
//
//  Supabase-backed acceptance log. Writes go through the
//  `record_terms_acceptance` RPC rather than a direct insert, for two reasons:
//
//  1. The server stamps `accepted_at` and the caller's IP from the request
//     headers. A client-supplied timestamp or address proves nothing, and RLS
//     alone can't stop a client from sending whatever it likes in those columns.
//  2. The RPC is idempotent on (user, document, version), so a retry after a
//     dropped connection doesn't create a duplicate record.
//

import Foundation
import Supabase

struct LegalService: LegalServicing {
    private let client = SupabaseManager.shared.client

    func recordAcceptance(of document: LegalDocument) async throws {
        try await client
            .rpc("record_terms_acceptance",
                 params: AcceptanceParams(
                     p_document: document.rawValue,
                     p_version: document.version,
                     p_platform: "ios"
                 ))
            .execute()
    }

    func fetchAcceptances() async throws -> [TermsAcceptance] {
        try await client
            .from("terms_acceptances")
            .select("id, user_id, document, version, accepted_at, platform")
            .order("accepted_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - Encodable RPC params (snake_case to match the function signature)

    private struct AcceptanceParams: Encodable {
        let p_document: String
        let p_version: String
        let p_platform: String
    }
}
