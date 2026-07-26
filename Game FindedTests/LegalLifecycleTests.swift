//
//  LegalLifecycleTests.swift
//  Game FindedTests
//
//  Launch gates, material re-consent, and account-deletion lifecycle tests.
//

import Foundation
import Testing
@testable import Game_Finded

struct LegalLifecycleTests {

    @Test(arguments: [
        ("1.0.0", true),
        ("2.3.1", true),
        ("1.0.0-rc.1", true),
        ("2026-07-26", false),
        ("1.0", false),
        ("v1.0.0", false)
    ])
    func semanticVersionValidation(version: String, expected: Bool) {
        #expect(LegalSemanticVersion.isValid(version) == expected)
    }

    @Test func publicationIsBlockedWhenRequiredDocumentIsMissing() {
        let bundle = Self.bundleDescriptors()
        let publications = Self.publications().filter { $0.document != .safetyGuidelines }

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: bundle,
            publications: publications,
            acceptances: [],
            now: Self.now
        )

        #expect(decision.blockers.contains { $0.code == .missingPublishedDocument
            && $0.document == .safetyGuidelines })
    }

    @Test func publicationIsBlockedWhenAppAndWebsiteChecksumsDiffer() {
        let bundle = Self.bundleDescriptors()
        var publications = Self.publications()
        publications[0] = publications[0].copy(webContentChecksum: "different")

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: bundle,
            publications: publications,
            acceptances: [],
            now: Self.now
        )

        #expect(decision.blockers.contains { $0.code == .webChecksumMismatch })
    }

    @Test func bodyChangeWithoutMatchingPublishedChecksumIsBlocked() {
        var bundle = Self.bundleDescriptors()
        bundle[0] = BundledLegalDocument(
            document: bundle[0].document,
            version: bundle[0].version,
            contentChecksum: "changed-body-same-version",
            hasUnresolvedDecisions: false
        )

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: bundle,
            publications: Self.publications(),
            acceptances: [],
            now: Self.now
        )

        #expect(decision.blockers.contains { $0.code == .checksumMismatch })
    }

    @Test func publicationIsBlockedWhenBundledDraftHasUnresolvedCounselInput() {
        var bundle = Self.bundleDescriptors()
        bundle[0] = BundledLegalDocument(
            document: bundle[0].document,
            version: bundle[0].version,
            contentChecksum: bundle[0].contentChecksum,
            hasUnresolvedDecisions: true
        )

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: bundle,
            publications: Self.publications(),
            acceptances: [],
            now: Self.now
        )

        #expect(decision.blockers.contains { $0.code == .unresolvedCounselInput })
    }

    @Test func firstConsentRequiresEveryAcceptanceDocument() {
        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: Self.bundleDescriptors(),
            publications: Self.publications(),
            acceptances: [],
            now: Self.now
        )

        #expect(decision.requiredConsent.map(\.document) == [.termsOfService, .privacyPolicy])
    }

    @Test func materialVersionRequiresExactNewAcceptance() {
        let publications = Self.publications()
        let oldTerms = TermsAcceptance(
            id: UUID(),
            userId: UUID(),
            document: .termsOfService,
            version: "1.0.0",
            acceptedAt: Self.now.addingTimeInterval(-10),
            platform: "ios",
            legalDocumentId: UUID(),
            documentChecksum: "old",
            consentFlowVersion: "1"
        )
        let privacy = Self.acceptance(for: publications[1])

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: Self.bundleDescriptors(),
            publications: publications,
            acceptances: [oldTerms, privacy],
            now: Self.now
        )

        #expect(decision.requiredConsent.map(\.document) == [.termsOfService])
    }

    @Test func nonMaterialVersionKeepsPriorAcceptanceValid() {
        var publications = Self.publications()
        publications[0] = publications[0].copy(requiresReconsent: false)
        let oldTerms = TermsAcceptance(
            id: UUID(),
            userId: UUID(),
            document: .termsOfService,
            version: "1.0.0",
            acceptedAt: Self.now.addingTimeInterval(-10),
            platform: "ios",
            legalDocumentId: UUID(),
            documentChecksum: "old",
            consentFlowVersion: "1"
        )
        let privacy = Self.acceptance(for: publications[1])

        let decision = LegalAccessEvaluator.evaluate(
            bundledDocuments: Self.bundleDescriptors(),
            publications: publications,
            acceptances: [oldTerms, privacy],
            now: Self.now
        )

        #expect(decision.requiredConsent.isEmpty)
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func bundleDescriptors() -> [BundledLegalDocument] {
        LegalDocument.allCases.enumerated().map { index, document in
            BundledLegalDocument(
                document: document,
                version: "1.0.\(index)",
                contentChecksum: "checksum-\(index)",
                hasUnresolvedDecisions: false
            )
        }
    }

    private static func publications() -> [LegalDocumentPublication] {
        bundleDescriptors().enumerated().map { index, bundled in
            LegalDocumentPublication(
                id: UUID(),
                document: bundled.document,
                title: bundled.document.title,
                version: bundled.version,
                effectiveAt: now.addingTimeInterval(-100),
                publishedAt: now.addingTimeInterval(-200),
                lastUpdatedAt: now.addingTimeInterval(-300),
                contentChecksum: bundled.contentChecksum,
                appContentChecksum: bundled.contentChecksum,
                webContentChecksum: bundled.contentChecksum,
                requiresAcceptance: index < 2,
                requiresReconsent: index == 0,
                contactMethod: "legal@example.test",
                approvalTimestamp: now.addingTimeInterval(-400),
                contactReady: true,
                productControlsReady: true
            )
        }
    }

    private static func acceptance(for publication: LegalDocumentPublication) -> TermsAcceptance {
        TermsAcceptance(
            id: UUID(),
            userId: UUID(),
            document: publication.document,
            version: publication.version,
            acceptedAt: now,
            platform: "ios",
            legalDocumentId: publication.id,
            documentChecksum: publication.contentChecksum,
            consentFlowVersion: "1"
        )
    }
}

@MainActor
struct LegalCenterViewModelTests {

    @Test func loadFailureBlocksNormalUse() async {
        let service = MockLegalService()
        service.publicationsResult = .failure(TestError.notStubbed)
        let viewModel = LegalCenterViewModel(
            legalService: service,
            bundledDocuments: []
        )

        await viewModel.load()

        guard case .blocked = viewModel.state else {
            Issue.record("Expected legal publication failure to block normal use")
            return
        }
        #expect(service.fetchPublicationsCallCount == 1)
    }

    @Test func acceptingRequiredDocumentsUsesServerAuthoritativeRpcThenReloads() async {
        let service = MockLegalService()
        service.publicationsResult = .success([])
        let viewModel = LegalCenterViewModel(
            legalService: service,
            bundledDocuments: []
        )

        let accepted = await viewModel.acceptRequiredDocuments()

        #expect(accepted == true)
        #expect(service.recordRequiredCallCount == 1)
        #expect(service.fetchPublicationsCallCount == 1)
    }
}

@MainActor
struct AccountDeletionViewModelTests {

    @Test func requestReturnsDurableStatus() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        service.deletionRequestResult = .success(nil)
        service.requestDeletionResult = .success(.fixture(status: .pendingReview))
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let requested = await viewModel.requestDeletion()

        #expect(requested)
        #expect(viewModel.request?.status == .pendingReview)
        #expect(service.requestDeletionCallCount == 1)
    }

    @Test func requestFailureSurfacesActionError() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        service.deletionRequestResult = .success(nil)
        service.requestDeletionResult = .failure(TestError.notStubbed)
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let requested = await viewModel.requestDeletion()

        #expect(requested == false)
        #expect(viewModel.actionError != nil)
    }
}

private extension LegalDocumentPublication {
    func copy(
        webContentChecksum: String? = nil,
        requiresReconsent: Bool? = nil
    ) -> LegalDocumentPublication {
        LegalDocumentPublication(
            id: id,
            document: document,
            title: title,
            version: version,
            effectiveAt: effectiveAt,
            publishedAt: publishedAt,
            lastUpdatedAt: lastUpdatedAt,
            contentChecksum: contentChecksum,
            appContentChecksum: appContentChecksum,
            webContentChecksum: webContentChecksum ?? self.webContentChecksum,
            requiresAcceptance: requiresAcceptance,
            requiresReconsent: requiresReconsent ?? self.requiresReconsent,
            contactMethod: contactMethod,
            approvalTimestamp: approvalTimestamp,
            contactReady: contactReady,
            productControlsReady: productControlsReady
        )
    }
}

private extension AccountDeletionPolicy {
    static func fixture() -> AccountDeletionPolicy {
        AccountDeletionPolicy(
            deletionSummary: "Profile data is deleted or de-identified.",
            retentionSummary: "Required records may be retained.",
            reservationSummary: "Future paid reservations are reviewed first.",
            completionTiming: "Timing supplied by the approved policy.",
            isPublicationReady: true
        )
    }
}

private extension AccountDeletionRequest {
    static func fixture(status: AccountDeletionStatus) -> AccountDeletionRequest {
        AccountDeletionRequest(
            id: UUID(),
            status: status,
            requestedAt: Date(timeIntervalSince1970: 1_800_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            userVisibleStatus: "Pending review"
        )
    }
}
