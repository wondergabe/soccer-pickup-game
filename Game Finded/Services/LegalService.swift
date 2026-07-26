//
//  LegalService.swift
//  Game Finded
//
//  Supabase-backed legal publication, acceptance, and deletion lifecycle.
//

import Foundation
import Supabase

struct LegalService: LegalServicing {
    private let client = SupabaseManager.shared.client

    func fetchCurrentPublications() async throws -> [LegalDocumentPublication] {
        if AppLegal.usesSimulatedCounselApproval {
            return try await PrelaunchLegalService.shared.fetchCurrentPublications()
        }
        return try await client
            .from("current_legal_documents")
            .select("""
                id, document_identifier, title, version, effective_at,
                published_at, last_updated_at, content_checksum,
                app_content_checksum, web_content_checksum,
                requires_acceptance, requires_reconsent, contact_method,
                approval_timestamp, contact_ready, product_controls_ready
                """)
            .order("document_identifier")
            .execute()
            .value
    }

    func fetchAcceptances() async throws -> [TermsAcceptance] {
        if AppLegal.usesSimulatedCounselApproval {
            return try await PrelaunchLegalService.shared.fetchAcceptances()
        }
        return try await client
            .from("terms_acceptances")
            .select("""
                id, user_id, document, version, accepted_at, platform,
                legal_document_id, document_checksum, consent_flow_version
                """)
            .order("accepted_at", ascending: false)
            .execute()
            .value
    }

    func recordCurrentRequiredAcceptances(consentFlowVersion: String) async throws {
        if AppLegal.usesSimulatedCounselApproval {
            try await PrelaunchLegalService.shared.recordCurrentRequiredAcceptances(
                consentFlowVersion: consentFlowVersion
            )
            return
        }
        try await client
            .rpc(
                "record_required_legal_acceptances",
                params: ConsentParams(
                    p_platform: "ios",
                    p_consent_flow_version: consentFlowVersion
                )
            )
            .execute()
    }

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy {
        if AppLegal.usesSimulatedCounselApproval {
            return try await PrelaunchLegalService.shared.fetchAccountDeletionPolicy()
        }
        return try await client
            .from("account_deletion_policy")
            .select()
            .single()
            .execute()
            .value
    }

    func fetchAccountDeletionRequest() async throws -> AccountDeletionRequest? {
        if AppLegal.usesSimulatedCounselApproval {
            return try await PrelaunchLegalService.shared.fetchAccountDeletionRequest()
        }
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
        if AppLegal.usesSimulatedCounselApproval {
            return try await PrelaunchLegalService.shared.requestAccountDeletion()
        }
        return try await client
            .rpc("request_account_deletion")
            .execute()
            .value
    }

    private struct ConsentParams: Encodable {
        let p_platform: String
        let p_consent_flow_version: String
    }
}
