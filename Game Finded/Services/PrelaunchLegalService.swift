//
//  PrelaunchLegalService.swift
//  Game Finded
//
//  Isolated legal lifecycle fixtures for end-to-end pre-launch app testing.
//  Nothing here is a legal approval or a production persistence mechanism.
//

import Foundation

actor PrelaunchLegalService: LegalServicing {
    static let shared = PrelaunchLegalService()

    private var acceptances: [TermsAcceptance] = []
    private var deletionRequest: AccountDeletionRequest?

    private let effectiveDate = Date(timeIntervalSince1970: 1_785_024_000)
    private let requiredDocuments: [LegalDocument] = [.termsOfService, .privacyPolicy]

    func fetchCurrentPublications() async throws -> [LegalDocumentPublication] {
        LegalDocument.allCases.map(publication)
    }

    func fetchAcceptances() async throws -> [TermsAcceptance] {
        acceptances.sorted { $0.acceptedAt > $1.acceptedAt }
    }

    func recordCurrentRequiredAcceptances(consentFlowVersion: String) async throws {
        let now = Date()
        for document in requiredDocuments {
            let published = publication(document)
            guard !acceptances.contains(where: {
                $0.legalDocumentId == published.id &&
                $0.documentChecksum == published.contentChecksum
            }) else { continue }
            acceptances.append(
                TermsAcceptance(
                    id: UUID(),
                    userId: nil,
                    document: document,
                    version: document.version,
                    acceptedAt: now,
                    platform: "ios-prelaunch-simulation",
                    legalDocumentId: published.id,
                    documentChecksum: document.contentChecksum,
                    consentFlowVersion: consentFlowVersion
                )
            )
        }
    }

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy {
        AccountDeletionPolicy(
            deletionSummary: "TEST MODE: simulates deletion of the player account and direct profile data.",
            retentionSummary: "TEST MODE: simulates approved payment, fraud, dispute, safety, and legal-hold exceptions without asserting production retention periods.",
            reservationSummary: "TEST MODE: future paid reservations must receive an explicit cancellation, attendance, transfer, or refund outcome.",
            completionTiming: "TEST MODE: the request moves through the simulated status lifecycle during pre-launch testing.",
            isPublicationReady: true
        )
    }

    func fetchAccountDeletionRequest() async throws -> AccountDeletionRequest? {
        deletionRequest
    }

    func requestAccountDeletion() async throws -> AccountDeletionRequest {
        if let deletionRequest { return deletionRequest }
        let now = Date()
        let request = AccountDeletionRequest(
            id: UUID(),
            status: .pendingReview,
            requestedAt: now,
            updatedAt: now,
            userVisibleStatus: "TEST MODE: your simulated deletion request is pending review."
        )
        deletionRequest = request
        return request
    }

    private func publication(_ document: LegalDocument) -> LegalDocumentPublication {
        LegalDocumentPublication(
            id: fixtureID(for: document),
            document: document,
            title: document.title,
            version: document.version,
            effectiveAt: effectiveDate,
            publishedAt: effectiveDate,
            lastUpdatedAt: effectiveDate,
            contentChecksum: document.contentChecksum,
            appContentChecksum: document.contentChecksum,
            webContentChecksum: document.contentChecksum,
            requiresAcceptance: requiredDocuments.contains(document),
            requiresReconsent: true,
            contactMethod: "PRE-LAUNCH SIMULATION — no production legal contact",
            approvalTimestamp: effectiveDate,
            contactReady: true,
            productControlsReady: true
        )
    }

    private func fixtureID(for document: LegalDocument) -> UUID {
        switch document {
        case .termsOfService:
            UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        case .privacyPolicy:
            UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        case .refundPolicy:
            UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
        case .communityStandards:
            UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
        case .safetyGuidelines:
            UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
        }
    }
}
