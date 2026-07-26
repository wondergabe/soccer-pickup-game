//
//  LegalDocument.swift
//  Game Finded
//
//  The player-facing legal-document set as addressable, versioned values.
//
//  Two things matter here beyond display:
//
//  1. **Version.** Every acceptance is recorded against `version`, so we can
//     prove *which* wording a given player agreed to. Bump it whenever the body
//     text changes materially; never reuse a version for different text.
//  2. **Unresolved decisions.** The source documents ship with `[bracketed]`
//     items that are business decisions, not drafting gaps we can invent our way
//     out of. `unresolvedDecisions` finds them so they can't be shipped by
//     accident — the viewer flags them in DEBUG and a test pins the exact set.
//
//  Pure and side-effect-free; the body text lives in `LegalDocumentText`.
//

import CryptoKit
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

    /// Semantic wording identifier. These are deliberately pre-release versions:
    /// every body remains a counsel-review draft and cannot be published.
    var version: String {
        switch self {
        case .termsOfService: "0.2.0-draft.1"
        case .privacyPolicy: "0.2.0-draft.1"
        case .refundPolicy: "0.1.0-draft.1"
        case .communityStandards: "0.1.0-draft.1"
        case .safetyGuidelines: "0.1.0-draft.1"
        }
    }

    /// Human-readable effective date shown at the top of the document.
    var effectiveDate: String {
        switch self {
        case .termsOfService, .privacyPolicy, .refundPolicy,
             .communityStandards, .safetyGuidelines:
            "Not yet effective"
        }
    }

    var lastUpdatedDate: String { "July 26, 2026" }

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

    /// SHA-256 of the exact bundled UTF-8 body. Publication records pin this
    /// value for app/web parity and immutable acceptance evidence.
    var contentChecksum: String {
        SHA256.hash(data: Data(body.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    var bundledDescriptor: BundledLegalDocument {
        BundledLegalDocument(
            document: self,
            version: version,
            contentChecksum: contentChecksum,
            hasUnresolvedDecisions: !unresolvedDecisions.isEmpty
        )
    }

    static var bundledDescriptors: [BundledLegalDocument] {
        allCases.map(\.bundledDescriptor)
    }

    // MARK: Pre-launch checks

    /// Every `[bracketed]` business decision still outstanding in this document,
    /// in document order and de-duplicated.
    ///
    /// Markdown links (`[text](url)`) are not decisions, so they're excluded.
    var unresolvedDecisions: [String] { Self.unresolvedDecisions(in: body) }

    /// A bundle alone never authorizes production display. It must be complete
    /// and match an effective, approved server publication.
    var isReadyForPublicationRecord: Bool {
        unresolvedDecisions.isEmpty && LegalSemanticVersion.isValid(version)
    }

    /// Draft-level readiness retained for diagnostics. Production presentation
    /// additionally requires a compatible `LegalDocumentPublication`.
    var isReadyToPublish: Bool { isReadyForPublicationRecord }

    /// Scans Markdown for `[…]` spans that aren't link labels. Left non-private
    /// so it can be unit-tested directly against small inputs.
    static func unresolvedDecisions(in markdown: String) -> [String] {
        var found: [String] = []
        var seen: Set<String> = []
        var depth = 0
        var current = ""
        var index = markdown.startIndex

        while index < markdown.endIndex {
            let character = markdown[index]
            let next = markdown.index(after: index)

            if character == "[" {
                if depth > 0 { current.append(character) }
                depth += 1
            } else if character == "]" && depth > 0 {
                depth -= 1
                if depth == 0 {
                    // `](` means this was a link label, not a decision.
                    let isLink = next < markdown.endIndex && markdown[next] == "("
                    let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !isLink, !text.isEmpty, seen.insert(text).inserted {
                        found.append(text)
                    }
                    current = ""
                } else {
                    current.append(character)
                }
            } else if depth > 0 {
                current.append(character)
            }

            index = next
        }

        return found
    }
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
    let legalDocumentId: UUID?
    let documentChecksum: String?
    let consentFlowVersion: String?

    init(
        id: UUID,
        userId: UUID?,
        document: LegalDocument,
        version: String,
        acceptedAt: Date,
        platform: String?,
        legalDocumentId: UUID? = nil,
        documentChecksum: String? = nil,
        consentFlowVersion: String? = nil
    ) {
        self.id = id
        self.userId = userId
        self.document = document
        self.version = version
        self.acceptedAt = acceptedAt
        self.platform = platform
        self.legalDocumentId = legalDocumentId
        self.documentChecksum = documentChecksum
        self.consentFlowVersion = consentFlowVersion
    }

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case document
        case version
        case acceptedAt = "accepted_at"
        case platform
        case legalDocumentId = "legal_document_id"
        case documentChecksum = "document_checksum"
        case consentFlowVersion = "consent_flow_version"
    }
}
