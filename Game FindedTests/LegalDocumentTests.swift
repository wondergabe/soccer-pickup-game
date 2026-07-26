//
//  LegalDocumentTests.swift
//  Game FindedTests
//
//  Covers the signup clickwrap gate, and pins the properties of the shipped
//  legal documents that would be expensive to get wrong: that they parse, that
//  their published refund windows match the ones the app actually enforces, and
//  that the set of unresolved business decisions is exactly the set we know
//  about — so resolving one, or adding one, is a deliberate act with a test
//  change attached.
//

import Testing
import Foundation
@testable import Game_Finded

// MARK: - Signup consent

@MainActor
struct SignupConsentTests {

    @Test func startsUnagreed() {
        // A pre-ticked box is not assent. If this ever defaults to true, the
        // acceptance records the app writes stop being worth anything.
        #expect(SignupConsent().agreedToTerms == false)
        #expect(SignupConsent().isComplete == false)
    }

    @Test func blocksSignupUntilAgreed() {
        var consent = SignupConsent()
        #expect(consent.validationMessage == SignupConsent.validationMessage)
        consent.agreedToTerms = true
        #expect(consent.validationMessage == nil)
        #expect(consent.isComplete)
    }

    @Test func coversBothDocuments() {
        #expect(SignupConsent.documents == [.termsOfService, .privacyPolicy])
    }

    @Test func labelLinksToBothDocuments() {
        let label = SignupConsent.markdownLabel
        for document in SignupConsent.documents {
            #expect(label.contains("[\(document.title)](\(document.url.absoluteString))"))
        }
    }

    @Test func accessibilityLabelNamesBothDocumentsWithoutMarkup() {
        let label = SignupConsent.accessibilityLabel
        #expect(label.contains("Terms of Service"))
        #expect(label.contains("Privacy Policy"))
        #expect(!label.contains("["))
    }
}

// MARK: - Documents

@MainActor
struct LegalDocumentTests {

    @Test(arguments: LegalDocument.allCases)
    func hasIdentityAndBody(_ document: LegalDocument) {
        #expect(!document.title.isEmpty)
        #expect(!document.version.isEmpty)
        #expect(!document.effectiveDate.isEmpty)
        #expect(document.body.count > 4_000)
        #expect(document.url.host() == "getkickr.com")
    }

    @Test(arguments: LegalDocument.allCases)
    func parsesIntoBlocksStartingWithItsTitle(_ document: LegalDocument) {
        let blocks = document.blocks
        #expect(blocks.count > 40)
        #expect(blocks.first == .heading(level: 1, text: "kickr \(document.title)"))
    }

    @Test(arguments: LegalDocument.allCases)
    func namesTheOperatingEntity(_ document: LegalDocument) {
        #expect(document.body.contains(AppLegal.entityName))
        #expect(document.body.contains(AppLegal.formationState))
    }

    @Test func documentsAreDistinct() {
        #expect(LegalDocument.termsOfService.body != LegalDocument.privacyPolicy.body)
        #expect(LegalDocument.termsOfService.rawValue == "terms_of_service")
        #expect(LegalDocument.privacyPolicy.rawValue == "privacy_policy")
    }

    // MARK: Published policy vs. enforced behavior

    @Test func publishedRefundWindowsMatchTheOnesTheAppEnforces() {
        // RefundPolicy is what actually runs: full above 24h and none inside
        // 24h. Section 7 of the Terms states the same numbers,
        // and a policy the app doesn't honor is a consumer-protection problem,
        // not a copy problem. Assert both ends agree.
        let kickoff = Date(timeIntervalSince1970: 1_800_000_000)
        let policy = RefundPolicy(kickoff: kickoff)

        #expect(policy.current(now: kickoff.addingTimeInterval(-25 * 3600)) == RefundPolicy.Tier.full)
        #expect(policy.current(now: kickoff.addingTimeInterval(-3 * 3600)) == RefundPolicy.Tier.none)
        #expect(policy.current(now: kickoff.addingTimeInterval(-1 * 3600)) == RefundPolicy.Tier.none)

        let terms = LegalDocument.termsOfService.body
        #expect(terms.contains("more than 24 hours"))
        #expect(terms.contains("within 24 hours"))
        #expect(!terms.contains("**50% refund**"))
    }

    @Test func privacyPolicyDoesNotClaimPracticesTheAppDoesNotHave() {
        let privacy = LegalDocument.privacyPolicy.body
        // The project has no analytics, attribution, or advertising SDK — only
        // supabase-swift and stripe-ios. These statements are true today and
        // must be revisited the moment that changes.
        #expect(privacy.contains("does not sell personal information"))
        #expect(privacy.contains("does not track you across other companies' apps"))
        // Location is when-in-use only (see the Info.plist build settings) and
        // LocationService never uploads a coordinate.
        #expect(privacy.contains("not transmitted to or stored on our servers"))
        #expect(privacy.contains("do **not** collect background location"))
        // HealthManager makes no network calls.
        #expect(privacy.contains("never transmitted to our servers"))
    }

    @Test func termsDisclaimScreeningTheAppDoesNotDo() {
        let terms = LegalDocument.termsOfService.body
        #expect(terms.contains("does not conduct background checks"))
        #expect(terms.contains("at least **18 years old**"))
    }

    // MARK: Pre-launch gate

    @Test func unresolvedDecisionsAreExactlyTheKnownSet() {
        // Every entry here is a business decision that has to be made before
        // these documents can be published. Resolving one means deleting a line
        // from this test — which is the point: nothing gets resolved silently,
        // and nothing new gets added without showing up in a diff.
        #expect(LegalDocument.termsOfService.unresolvedDecisions == [
            "PAYOUT PROCESSOR",
            "PAYOUT SCHEDULE",
            "EARLY-STOPPAGE REFUND RULE",
            "HOST INSURANCE MINIMUM",
            "FACILITY INSURANCE MINIMUM",
            "DMCA AGENT NAME AND ADDRESS",
            "NOTICE MAILING ADDRESS"
        ])
        #expect(LegalDocument.privacyPolicy.unresolvedDecisions == [
            "LOG RETENTION PERIOD",
            "ACCOUNT DELETION CONTROL"
        ])
        #expect(LegalDocument.allCases.allSatisfy { !$0.isReadyToPublish })
    }

    @Test func markdownLinksAreNotMistakenForUnresolvedDecisions() {
        let markdown = "See the [Privacy Policy](https://getkickr.com/privacy) and decide [A THING]."
        #expect(LegalDocument.unresolvedDecisions(in: markdown) == ["A THING"])
    }

    @Test func unresolvedDecisionsAreDeduplicatedInDocumentOrder() {
        let markdown = "[SECOND] then [FIRST] then [SECOND] again."
        #expect(LegalDocument.unresolvedDecisions(in: markdown) == ["SECOND", "FIRST"])
    }

    @Test func documentWithNoBracketsIsReadyToPublish() {
        #expect(LegalDocument.unresolvedDecisions(in: "All settled. See [docs](https://x.test).").isEmpty)
    }
}
