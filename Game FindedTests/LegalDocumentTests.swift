//
//  LegalDocumentTests.swift
//  Game FindedTests
//
//  Covers signup consent and the documents bundled directly in the app.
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
        #expect(document.body.count > 500)
        #expect(document.url.host() == "getkickr.com")
    }

    @Test(arguments: LegalDocument.allCases)
    func parsesIntoBlocksStartingWithItsTitle(_ document: LegalDocument) {
        let blocks = document.blocks
        #expect(blocks.count > 5)
        #expect(blocks.first == .heading(level: 1, text: "kickr \(document.title)"))
    }

    @Test(arguments: LegalDocument.allCases)
    func namesTheOperatingEntity(_ document: LegalDocument) {
        #expect(document.body.contains(AppLegal.entityName))
        if SignupConsent.documents.contains(document) {
            #expect(document.body.contains(AppLegal.formationState))
        }
    }

    @Test func documentsAreDistinct() {
        #expect(LegalDocument.termsOfService.body != LegalDocument.privacyPolicy.body)
        #expect(LegalDocument.termsOfService.rawValue == "terms_of_service")
        #expect(LegalDocument.privacyPolicy.rawValue == "privacy_policy")
    }

    @Test(arguments: LegalDocument.allCases)
    func publishedDocumentsContainNoDraftMarkersOrPlaceholders(_ document: LegalDocument) {
        let body = document.body.lowercased()
        let forbidden = [
            "not yet effective",
            "not approved",
            "[counsel",
            "[approved",
            "[monitored",
            "[early stoppage",
            "[host insurance",
            "[dmca",
            "[notice address",
            "placeholder text"
        ]

        for marker in forbidden {
            #expect(!body.contains(marker))
        }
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
        #expect(!privacy.contains("pay out Host and Facility amounts"))
    }

    @Test func termsDisclaimScreeningTheAppDoesNotDo() {
        let terms = LegalDocument.termsOfService.body
        #expect(terms.contains("does not conduct background checks"))
        #expect(terms.contains("at least **18 years old**"))
    }

}
