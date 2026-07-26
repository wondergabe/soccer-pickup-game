import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct PrelaunchLegalServiceTests {
    @Test func suppliesCompleteCompatiblePlayerPublicationSet() async throws {
        let service = PrelaunchLegalService()
        let publications = try await service.fetchCurrentPublications()

        #expect(Set(publications.map(\.document)) == Set(LegalDocument.allCases))
        #expect(publications.allSatisfy {
            $0.contentChecksum == $0.document.contentChecksum &&
            $0.appContentChecksum == $0.document.contentChecksum &&
            $0.webContentChecksum == $0.document.contentChecksum &&
            $0.approvalTimestamp != nil &&
            $0.contactReady &&
            $0.productControlsReady
        })
    }

    @Test func recordsSimulatedRequiredAcceptances() async throws {
        let service = PrelaunchLegalService()

        try await service.recordCurrentRequiredAcceptances(consentFlowVersion: "test")
        let acceptances = try await service.fetchAcceptances()

        #expect(Set(acceptances.map(\.document)) == Set(SignupConsent.documents))
        #expect(acceptances.allSatisfy { $0.platform == "ios-prelaunch-simulation" })
    }

    @Test func simulatesDeletionRequestWithoutProductionMutation() async throws {
        let service = PrelaunchLegalService()
        let policy = try await service.fetchAccountDeletionPolicy()
        let request = try await service.requestAccountDeletion()
        let fetchedRequest = try await service.fetchAccountDeletionRequest()

        #expect(policy.isPublicationReady)
        #expect(policy.deletionSummary.contains("TEST MODE"))
        #expect(request.status == .pendingReview)
        #expect(fetchedRequest == request)
    }
}
