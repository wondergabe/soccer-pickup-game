import Foundation

enum SupportCaseKind: String, Codable, CaseIterable {
    case service
    case safety
}

enum SupportSeverity: String, Codable, CaseIterable, Identifiable {
    case s0
    case s1
    case s2
    case s3
    case s4

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }

    var explanation: String {
        switch self {
        case .s0: "Immediate danger or ongoing serious harm"
        case .s1: "Active game failure or severe safety allegation"
        case .s2: "Material payment or service issue"
        case .s3: "Routine support"
        case .s4: "Feedback or information"
        }
    }
}

enum SupportCategory: String, Codable, CaseIterable, Identifiable {
    case paymentFailed = "payment_failed"
    case duplicateCharge = "duplicate_or_unrecognized_charge"
    case refundMissing = "refund_missing"
    case gameCancelled = "game_cancelled"
    case facilityClosed = "facility_closed_or_inaccessible"
    case incorrectDirections = "incorrect_location_or_field"
    case hostAbsent = "host_absent_or_late"
    case cannotFindGame = "cannot_find_game"
    case rosterError = "roster_or_waitlist_error"
    case calendarIssue = "calendar_or_notification_issue"
    case accountAccess = "account_access"
    case privacyOrDeletion = "privacy_or_deletion"
    case appDefect = "app_defect"
    case generalQuestion = "other_service"
    case harassment = "harassment_or_bullying"
    case discrimination = "discrimination_or_hate"
    case threatOrViolence = "threat_or_violence"
    case dangerousPlay = "dangerous_or_reckless_play"
    case sexualMisconduct = "sexual_misconduct"
    case stalking = "stalking_or_unwanted_contact"
    case fraudOrImpersonation = "fraud_or_impersonation"
    case underageParticipant = "suspected_underage_participant"
    case unsafeFacility = "unsafe_facility_condition"
    case injuryOrMedicalEvent = "injury_or_medical_event"
    case prohibitedConduct = "weapons_drugs_or_prohibited_conduct"
    case otherSafety = "other_safety"

    var id: String { rawValue }

    var kind: SupportCaseKind {
        switch self {
        case .paymentFailed, .duplicateCharge, .refundMissing, .gameCancelled,
             .facilityClosed, .incorrectDirections, .hostAbsent, .cannotFindGame,
             .rosterError, .calendarIssue, .accountAccess, .privacyOrDeletion,
             .appDefect, .generalQuestion:
            .service
        default:
            .safety
        }
    }

    var title: String {
        switch self {
        case .paymentFailed: "Payment failed"
        case .duplicateCharge: "Duplicate or unrecognized charge"
        case .refundMissing: "Refund missing"
        case .gameCancelled: "Game cancelled"
        case .facilityClosed: "Facility closed or inaccessible"
        case .incorrectDirections: "Address, access, parking, or field issue"
        case .hostAbsent: "Host absent or late"
        case .cannotFindGame: "I can't find the game"
        case .rosterError: "Roster or waitlist error"
        case .calendarIssue: "Calendar or notification issue"
        case .accountAccess: "Account access"
        case .privacyOrDeletion: "Privacy or deletion request"
        case .appDefect: "App problem"
        case .generalQuestion: "Other question or feedback"
        case .harassment: "Harassment or bullying"
        case .discrimination: "Discrimination or hate"
        case .threatOrViolence: "Threat or violence"
        case .dangerousPlay: "Dangerous or reckless play"
        case .sexualMisconduct: "Sexual misconduct"
        case .stalking: "Stalking or unwanted contact"
        case .fraudOrImpersonation: "Fraud or impersonation"
        case .underageParticipant: "Suspected underage participant"
        case .unsafeFacility: "Unsafe facility condition"
        case .injuryOrMedicalEvent: "Injury or medical event"
        case .prohibitedConduct: "Weapons, drugs, or prohibited conduct"
        case .otherSafety: "Other safety concern"
        }
    }

    /// A client-side presentation hint only. The server independently assigns and
    /// may change severity using category, immediate-danger, and game-time context.
    var suggestedSeverity: SupportSeverity {
        switch self {
        case .injuryOrMedicalEvent:
            .s0
        case .facilityClosed, .incorrectDirections, .hostAbsent, .cannotFindGame,
             .threatOrViolence, .sexualMisconduct, .prohibitedConduct:
            .s1
        case .paymentFailed, .duplicateCharge, .refundMissing, .gameCancelled,
             .rosterError, .privacyOrDeletion, .harassment, .discrimination,
             .dangerousPlay, .stalking, .fraudOrImpersonation,
             .underageParticipant, .unsafeFacility, .otherSafety:
            .s2
        case .calendarIssue, .accountAccess, .appDefect:
            .s3
        case .generalQuestion:
            .s4
        }
    }
}

enum SupportCaseStatus: String, Codable, CaseIterable, Identifiable {
    case new
    case triaged
    case waitingUser = "waiting_user"
    case inProgress = "in_progress"
    case escalated
    case resolved
    case closed

    var id: String { rawValue }

    var label: String {
        switch self {
        case .new: "Received"
        case .triaged: "In review"
        case .waitingUser: "Waiting for you"
        case .inProgress: "In progress"
        case .escalated: "Escalated"
        case .resolved: "Resolved"
        case .closed: "Closed"
        }
    }

    var isFinal: Bool { self == .resolved || self == .closed }
}

enum SupportSourceSurface: String, Codable {
    case profile
    case gameDetail = "game_detail"
    case myGames = "my_games"
    case paymentHistory = "payment_history"
    case postGame = "post_game"
    case refundFailure = "refund_failure"
}

struct SupportCaseContext: Equatable, Sendable {
    var matchID: UUID?
    var facilityID: UUID?
    var paymentID: UUID?
    var bookingStatus: String?
    var matchDisplay: String?
    var paymentDisplay: String?
    var sourceSurface: SupportSourceSurface

    init(
        matchID: UUID? = nil,
        facilityID: UUID? = nil,
        paymentID: UUID? = nil,
        bookingStatus: String? = nil,
        matchDisplay: String? = nil,
        paymentDisplay: String? = nil,
        sourceSurface: SupportSourceSurface = .profile
    ) {
        self.matchID = matchID
        self.facilityID = facilityID
        self.paymentID = paymentID
        self.bookingStatus = bookingStatus
        self.matchDisplay = matchDisplay
        self.paymentDisplay = paymentDisplay
        self.sourceSurface = sourceSurface
    }

    static func match(
        _ match: Match,
        currentUserID: UUID?,
        sourceSurface: SupportSourceSurface = .gameDetail
    ) -> SupportCaseContext {
        let facilityName = match.slot?.facility?.name ?? "Pickup game"
        let kickoff = match.slot.map {
            $0.startTime.formatted(date: .abbreviated, time: .shortened)
        }
        return SupportCaseContext(
            matchID: match.id,
            facilityID: match.slot?.facilityId,
            bookingStatus: match.myStatus(currentUserID),
            matchDisplay: [facilityName, kickoff].compactMap { $0 }.joined(separator: " · "),
            sourceSurface: sourceSurface
        )
    }

    static func payment(_ payment: PaymentRecord) -> SupportCaseContext {
        SupportCaseContext(
            paymentID: payment.id,
            paymentDisplay: "\(payment.facilityName) · \(payment.statusLabel)",
            sourceSurface: .paymentHistory
        )
    }

    var hasAttachedContext: Bool {
        matchID != nil || facilityID != nil || paymentID != nil || bookingStatus != nil
    }
}

struct SupportCaseDraft: Equatable, Sendable {
    let category: SupportCategory
    let subject: String
    let description: String
    let immediateDanger: Bool
    let occurredAt: Date?
    let emergencyServicesContacted: Bool?
    let context: SupportCaseContext
}

struct SupportCase: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    let caseNumber: String
    let category: SupportCategory
    let status: SupportCaseStatus
    let subject: String
    let matchID: UUID?
    let facilityID: UUID?
    let paymentID: UUID?
    let createdAt: Date
    let updatedAt: Date
    let resolvedAt: Date?
    let userVisibleResolution: String?

    enum CodingKeys: String, CodingKey {
        case id, category, status, subject
        case caseNumber = "case_number"
        case matchID = "match_id"
        case facilityID = "facility_id"
        case paymentID = "payment_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case resolvedAt = "resolved_at"
        case userVisibleResolution = "user_visible_resolution"
    }
}

enum SupportCaseEventType: String, Codable {
    case created
    case statusChanged = "status_changed"
    case userVisibleMessage = "user_visible_message"
    case informationRequested = "information_requested"
    case resolution
    case closed
    case reopened
}

struct SupportCaseEvent: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    let type: SupportCaseEventType
    let message: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, type, message
        case createdAt = "created_at"
    }
}

struct SupportCaseDetail: Codable, Equatable {
    let `case`: SupportCase
    let events: [SupportCaseEvent]
}

struct SupportOperationsCase: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    let caseNumber: String
    let requesterID: UUID
    let category: SupportCategory
    let severity: SupportSeverity
    let status: SupportCaseStatus
    let subject: String
    let description: String
    let matchID: UUID?
    let facilityID: UUID?
    let paymentID: UUID?
    let assignedTeam: String
    let assignedUserID: UUID?
    let escalationLevel: Int
    let createdAt: Date
    let updatedAt: Date
    let firstResponseDueAt: Date?
    let resolutionDueAt: Date?
    let resolvedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, category, severity, status, subject, description
        case caseNumber = "case_number"
        case requesterID = "requester_id"
        case matchID = "match_id"
        case facilityID = "facility_id"
        case paymentID = "payment_id"
        case assignedTeam = "assigned_team"
        case assignedUserID = "assigned_user_id"
        case escalationLevel = "escalation_level"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case firstResponseDueAt = "first_response_due_at"
        case resolutionDueAt = "resolution_due_at"
        case resolvedAt = "resolved_at"
    }

    var isOverdue: Bool {
        guard !status.isFinal else { return false }
        return firstResponseDueAt.map { $0 < Date() } ?? false
    }
}

struct SupportOperationsEvent: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    let eventType: String
    let visibility: String
    let actorRole: String
    let message: String?
    let oldValue: String?
    let newValue: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, visibility, message
        case eventType = "event_type"
        case actorRole = "actor_role"
        case oldValue = "old_value"
        case newValue = "new_value"
        case createdAt = "created_at"
    }
}

struct SupportOperationsCaseDetail: Codable, Equatable {
    let `case`: SupportOperationsCase
    let events: [SupportOperationsEvent]
}

enum SupportCaseOperation: Equatable {
    case assignToMe
    case setStatus(SupportCaseStatus)
    case setSeverity(SupportSeverity)
    case escalate
    case userMessage(String)
    case internalNote(String)
}
