//
//  LegalDocument.swift
//  Game Finded
//
//  The player-facing legal-document set as addressable, versioned values.
//
//  The documents are bundled with the app and rendered directly in SwiftUI.
//  They never depend on a remote publication or approval state.
//

import Foundation

// MARK: - Document

enum LegalDocument: String, CaseIterable, Identifiable, Codable {
    case termsOfService = "terms_of_service"
    case privacyPolicy = "privacy_policy"
    case refundPolicy = "refund_policy"
    case communityStandards = "community_standards"
    case safetyGuidelines = "safety_guidelines"

    var id: String { rawValue }

    /// Title shown in navigation bars and settings rows.
    var title: String {
        switch self {
        case .termsOfService: "Terms of Service"
        case .privacyPolicy: "Privacy Policy"
        case .refundPolicy: "Refund Policy"
        case .communityStandards: "Community Standards"
        case .safetyGuidelines: "Safety Guidelines"
        }
    }

    /// SF Symbol for the settings row.
    var systemImage: String {
        switch self {
        case .termsOfService: "doc.text"
        case .privacyPolicy: "hand.raised"
        case .refundPolicy: "arrow.uturn.backward.circle"
        case .communityStandards: "person.3"
        case .safetyGuidelines: "cross.case"
        }
    }

    /// Wording identifier recorded with acceptance of the signup documents.
    /// Bumped per document, so amending one does not relabel the others.
    var version: String {
        switch self {
        // Amended 2026-08-14: the waitlist was removed from the product, so the
        // Terms clause describing it and the Privacy references to it are gone.
        case .termsOfService, .privacyPolicy:
            "2026-08-14"
        case .refundPolicy, .communityStandards, .safetyGuidelines:
            "2026-07-26"
        }
    }

    /// Human-readable effective date shown at the top of the document.
    var effectiveDate: String {
        switch self {
        case .termsOfService, .privacyPolicy, .refundPolicy,
             .communityStandards, .safetyGuidelines:
            "July 26, 2026"
        }
    }

    var lastUpdatedDate: String {
        switch self {
        case .termsOfService, .privacyPolicy: "August 14, 2026"
        case .refundPolicy, .communityStandards, .safetyGuidelines: "July 26, 2026"
        }
    }

    /// Canonical web copy. The in-app reader is the primary surface, but the URL
    /// is what we link from emails, App Store Connect, and share sheets — and
    /// what the signup consent row points at.
    var url: URL {
        switch self {
        case .termsOfService: URL(string: "https://getkickr.com/terms")!
        case .privacyPolicy: URL(string: "https://getkickr.com/privacy")!
        case .refundPolicy: URL(string: "https://getkickr.com/refunds")!
        case .communityStandards: URL(string: "https://getkickr.com/community")!
        case .safetyGuidelines: URL(string: "https://getkickr.com/safety")!
        }
    }

    /// The full Markdown body.
    var body: String {
        switch self {
        case .termsOfService: LegalDocumentText.termsOfService
        case .privacyPolicy: LegalDocumentText.privacyPolicy
        case .refundPolicy: LegalDocumentText.refundPolicy
        case .communityStandards: LegalDocumentText.communityStandards
        case .safetyGuidelines: LegalDocumentText.safetyGuidelines
        }
    }

    /// Parsed blocks, ready to render.
    var blocks: [LegalBlock] { LegalMarkdown.parse(body) }

}

// MARK: - Signup consent

/// The clickwrap gate at account creation.
///
/// Deliberately a value type with the rule on it rather than a loose `Bool` in
/// the view: consent is the thing that has to be provably obtained, so the check
/// that gates sign-up and the copy that explains it live together and are tested
/// together. Starts `false` — an already-ticked box is not assent.
struct SignupConsent: Equatable {

    /// Whether the player has ticked "I agree…". Never default this to `true`.
    var agreedToTerms: Bool = false

    /// The documents a player is agreeing to, in the order they're named in the copy.
    static let documents: [LegalDocument] = [.termsOfService, .privacyPolicy]

    /// Consent copy, as Markdown so the two document names render as tappable
    /// links. Kept here so the wording and the gate can never drift apart.
    static var markdownLabel: String {
        let links = documents.map { "[\($0.title)](\($0.url.absoluteString))" }
        return "I agree to the " + links.joined(separator: " and ") + "."
    }

    /// Plain-text equivalent for VoiceOver and for anywhere Markdown won't render.
    static var accessibilityLabel: String {
        "I agree to the " + documents.map(\.title).joined(separator: " and ") + "."
    }

    /// The one-line nudge shown when someone tries to create an account without
    /// ticking the box. Also the message surfaced by `AuthViewModel`.
    static let validationMessage =
        "Please agree to the Terms of Service and Privacy Policy to create your account."

    /// The first unmet requirement, or `nil` when sign-up may proceed.
    var validationMessage: String? {
        agreedToTerms ? nil : Self.validationMessage
    }

    /// Whether account creation is allowed to proceed.
    var isComplete: Bool { validationMessage == nil }
}

// MARK: - Acceptance record

/// One recorded acceptance of one document, as returned by the backend.
///
/// The client never sets `acceptedAt` or `ipAddress` — both are stamped
/// server-side by the `record_terms_acceptance` RPC, because a timestamp or an
/// address the client chose is worth nothing as evidence.
struct TermsAcceptance: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID?
    let document: LegalDocument
    let version: String
    let acceptedAt: Date
    let platform: String?

    init(
        id: UUID,
        userId: UUID?,
        document: LegalDocument,
        version: String,
        acceptedAt: Date,
        platform: String?
    ) {
        self.id = id
        self.userId = userId
        self.document = document
        self.version = version
        self.acceptedAt = acceptedAt
        self.platform = platform
    }

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case document
        case version
        case acceptedAt = "accepted_at"
        case platform
    }
}
