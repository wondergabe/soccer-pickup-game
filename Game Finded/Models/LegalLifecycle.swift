//
//  LegalLifecycle.swift
//  Game Finded
//
//  Server-authoritative legal publication metadata, compatibility checks, and
//  the account-deletion request lifecycle.
//

import Foundation

// MARK: - Publication metadata

enum LegalSemanticVersion {
    private static let pattern =
        #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$"#

    static func isValid(_ value: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }
}

struct BundledLegalDocument: Equatable {
    let document: LegalDocument
    let version: String
    let contentChecksum: String
    let hasUnresolvedDecisions: Bool
}

struct LegalDocumentPublication: Codable, Identifiable, Equatable {
    let id: UUID
    let document: LegalDocument
    let title: String
    let version: String
    let effectiveAt: Date
    let publishedAt: Date
    let lastUpdatedAt: Date
    let contentChecksum: String
    let appContentChecksum: String
    let webContentChecksum: String
    let requiresAcceptance: Bool
    let requiresReconsent: Bool
    let contactMethod: String
    let approvalTimestamp: Date?
    let contactReady: Bool
    let productControlsReady: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case document = "document_identifier"
        case title
        case version
        case effectiveAt = "effective_at"
        case publishedAt = "published_at"
        case lastUpdatedAt = "last_updated_at"
        case contentChecksum = "content_checksum"
        case appContentChecksum = "app_content_checksum"
        case webContentChecksum = "web_content_checksum"
        case requiresAcceptance = "requires_acceptance"
        case requiresReconsent = "requires_reconsent"
        case contactMethod = "contact_method"
        case approvalTimestamp = "approval_timestamp"
        case contactReady = "contact_ready"
        case productControlsReady = "product_controls_ready"
    }
}

// MARK: - Publication and access gates

struct LegalPublicationBlocker: Equatable, Identifiable {
    enum Code: String, Equatable {
        case missingBundledDocument
        case missingPublishedDocument
        case invalidSemanticVersion
        case versionMismatch
        case checksumMismatch
        case webChecksumMismatch
        case unresolvedCounselInput
        case missingCounselApproval
        case contactNotReady
        case productControlNotReady
        case notYetEffective
        case serviceUnavailable
    }

    let code: Code
    let document: LegalDocument?
    let message: String

    var id: String { "\(code.rawValue):\(document?.rawValue ?? "global"):\(message)" }
}

struct LegalAccessDecision: Equatable {
    let blockers: [LegalPublicationBlocker]
    let requiredConsent: [LegalDocumentPublication]

    var allowsNormalUse: Bool { blockers.isEmpty && requiredConsent.isEmpty }
}

enum LegalAccessEvaluator {
    static func evaluate(
        bundledDocuments: [BundledLegalDocument],
        publications: [LegalDocumentPublication],
        acceptances: [TermsAcceptance],
        now: Date = Date()
    ) -> LegalAccessDecision {
        let bundledByDocument = Dictionary(
            bundledDocuments.map { ($0.document, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let publishedByDocument = Dictionary(
            publications.map { ($0.document, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var blockers: [LegalPublicationBlocker] = []

        for document in LegalDocument.allCases {
            guard let bundled = bundledByDocument[document] else {
                blockers.append(.init(
                    code: .missingBundledDocument,
                    document: document,
                    message: "\(document.title) is not bundled in this app release."
                ))
                continue
            }
            guard let publication = publishedByDocument[document] else {
                blockers.append(.init(
                    code: .missingPublishedDocument,
                    document: document,
                    message: "\(document.title) has no effective published record."
                ))
                continue
            }
            if !LegalSemanticVersion.isValid(publication.version) {
                blockers.append(.init(
                    code: .invalidSemanticVersion,
                    document: document,
                    message: "\(document.title) does not use a semantic version."
                ))
            }
            if bundled.version != publication.version {
                blockers.append(.init(
                    code: .versionMismatch,
                    document: document,
                    message: "\(document.title) app and publication versions differ."
                ))
            }
            if bundled.contentChecksum != publication.contentChecksum ||
                publication.appContentChecksum != publication.contentChecksum {
                blockers.append(.init(
                    code: .checksumMismatch,
                    document: document,
                    message: "\(document.title) app content does not match the approved publication."
                ))
            }
            if publication.webContentChecksum != publication.contentChecksum {
                blockers.append(.init(
                    code: .webChecksumMismatch,
                    document: document,
                    message: "\(document.title) website content does not match the approved publication."
                ))
            }
            if bundled.hasUnresolvedDecisions && !AppLegal.usesSimulatedCounselApproval {
                blockers.append(.init(
                    code: .unresolvedCounselInput,
                    document: document,
                    message: "\(document.title) still contains unresolved counsel-controlled input."
                ))
            }
            if publication.approvalTimestamp == nil {
                blockers.append(.init(
                    code: .missingCounselApproval,
                    document: document,
                    message: "\(document.title) has no approval record."
                ))
            }
            if publication.contactMethod.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                !publication.contactReady {
                blockers.append(.init(
                    code: .contactNotReady,
                    document: document,
                    message: "\(document.title) does not have an owned, operational contact route."
                ))
            }
            if !publication.productControlsReady {
                blockers.append(.init(
                    code: .productControlNotReady,
                    document: document,
                    message: "\(document.title) promises a control that is not operational."
                ))
            }
            if publication.effectiveAt > now {
                blockers.append(.init(
                    code: .notYetEffective,
                    document: document,
                    message: "\(document.title) is not effective yet."
                ))
            }
        }

        guard blockers.isEmpty else {
            return LegalAccessDecision(blockers: blockers, requiredConsent: [])
        }

        let requiredConsent = LegalDocument.allCases.compactMap { document -> LegalDocumentPublication? in
            guard let publication = publishedByDocument[document],
                  publication.requiresAcceptance else { return nil }
            let documentAcceptances = acceptances.filter { $0.document == document }
            if documentAcceptances.isEmpty { return publication }
            guard publication.requiresReconsent else { return nil }
            let acceptedCurrent = documentAcceptances.contains {
                $0.legalDocumentId == publication.id &&
                $0.version == publication.version &&
                $0.documentChecksum == publication.contentChecksum
            }
            return acceptedCurrent ? nil : publication
        }

        return LegalAccessDecision(blockers: [], requiredConsent: requiredConsent)
    }
}

// MARK: - Account deletion

enum AccountDeletionStatus: String, Codable, CaseIterable {
    case pendingReview = "pending_review"
    case reservationsRequireResolution = "reservations_require_resolution"
    case processing
    case completed
    case declined

    var title: String {
        switch self {
        case .pendingReview: "Pending review"
        case .reservationsRequireResolution: "Bookings need attention"
        case .processing: "Deletion in progress"
        case .completed: "Completed"
        case .declined: "Could not complete"
        }
    }
}

struct AccountDeletionPolicy: Codable, Equatable {
    let deletionSummary: String
    let retentionSummary: String
    let reservationSummary: String
    let completionTiming: String
    let isPublicationReady: Bool

    enum CodingKeys: String, CodingKey {
        case deletionSummary = "deletion_summary"
        case retentionSummary = "retention_summary"
        case reservationSummary = "reservation_summary"
        case completionTiming = "completion_timing"
        case isPublicationReady = "is_publication_ready"
    }
}

struct AccountDeletionRequest: Codable, Identifiable, Equatable {
    let id: UUID
    let status: AccountDeletionStatus
    let requestedAt: Date
    let updatedAt: Date
    let userVisibleStatus: String

    enum CodingKeys: String, CodingKey {
        case id
        case status
        case requestedAt = "requested_at"
        case updatedAt = "updated_at"
        case userVisibleStatus = "user_visible_status"
    }
}
