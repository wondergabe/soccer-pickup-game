//
//  Safety.swift
//  Game Finded
//
//  Requester-safe reporting and blocking models plus moderator-only action and
//  appeal projections. Raw allegations and reporter identity never appear in
//  subject-facing models.
//

import Foundation

// MARK: - Reporting

enum SafetySubjectType: String, Codable, CaseIterable, Identifiable {
    case user
    case host
    case game
    case facility
    case content

    var id: String { rawValue }

    var title: String {
        switch self {
        case .user: "Player"
        case .host: "Host"
        case .game: "Game"
        case .facility: "Facility"
        case .content: "Content"
        }
    }
}

enum SafetyReportSource: String, Codable {
    case safetyCenter = "safety_center"
    case playerProfile = "player_profile"
    case roster
    case hostProfile = "host_profile"
    case gameDetail = "game_detail"
    case facilityDetail = "facility_detail"
    case postGame = "post_game"
}

struct SafetyReportContext: Hashable {
    let subjectType: SafetySubjectType
    let subjectID: UUID
    let subjectDisplayName: String
    let matchID: UUID?
    let source: SafetyReportSource

    static func user(
        userID: UUID,
        displayName: String,
        matchID: UUID? = nil,
        source: SafetyReportSource = .playerProfile
    ) -> SafetyReportContext {
        SafetyReportContext(
            subjectType: .user,
            subjectID: userID,
            subjectDisplayName: displayName,
            matchID: matchID,
            source: source
        )
    }

    static func host(userID: UUID, displayName: String, matchID: UUID) -> SafetyReportContext {
        SafetyReportContext(
            subjectType: .host,
            subjectID: userID,
            subjectDisplayName: displayName,
            matchID: matchID,
            source: .hostProfile
        )
    }

    static func game(_ match: Match, source: SafetyReportSource = .gameDetail) -> SafetyReportContext {
        SafetyReportContext(
            subjectType: .game,
            subjectID: match.id,
            subjectDisplayName: match.slot?.facility?.name ?? "This game",
            matchID: match.id,
            source: source
        )
    }

    static func facility(_ facility: Facility, matchID: UUID? = nil) -> SafetyReportContext {
        SafetyReportContext(
            subjectType: .facility,
            subjectID: facility.id,
            subjectDisplayName: facility.name,
            matchID: matchID,
            source: .facilityDetail
        )
    }
}

enum SafetyReportCategory: String, Codable, CaseIterable, Identifiable {
    case harassment
    case discrimination
    case threatOrViolence = "threat_or_violence"
    case dangerousPlay = "dangerous_play"
    case sexualMisconduct = "sexual_misconduct"
    case stalking
    case fraudOrImpersonation = "fraud_or_impersonation"
    case suspectedUnderage = "suspected_underage"
    case weaponsOrDrugs = "weapons_or_drugs"
    case privateInformation = "private_information"
    case retaliation
    case repeatedNoShow = "repeated_no_show"
    case misleadingInformation = "misleading_information"
    case unsafeOrganization = "unsafe_organization"
    case hostAbsent = "host_absent"
    case overcapacity
    case prohibitedBehavior = "prohibited_behavior"
    case unsafeFieldCondition = "unsafe_field_condition"
    case facilityInaccessible = "facility_inaccessible"
    case facilityStaffHarassment = "facility_staff_harassment"
    case incorrectAccessInformation = "incorrect_access_information"
    case manipulatedRating = "manipulated_rating"
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .harassment: "Harassment or bullying"
        case .discrimination: "Discrimination or hate"
        case .threatOrViolence: "Threat or violence"
        case .dangerousPlay: "Dangerous or reckless play"
        case .sexualMisconduct: "Sexual misconduct"
        case .stalking: "Stalking or unwanted contact"
        case .fraudOrImpersonation: "Fraud or impersonation"
        case .suspectedUnderage: "Suspected underage participant"
        case .weaponsOrDrugs: "Weapons, drugs, or prohibited conduct"
        case .privateInformation: "Private information shared"
        case .retaliation: "Retaliation after a report"
        case .repeatedNoShow: "Repeated no-show or abandonment"
        case .misleadingInformation: "Incorrect or misleading information"
        case .unsafeOrganization: "Unsafe organization"
        case .hostAbsent: "Host absent"
        case .overcapacity: "Overcapacity"
        case .prohibitedBehavior: "Prohibited game behavior"
        case .unsafeFieldCondition: "Unsafe field condition"
        case .facilityInaccessible: "Locked or inaccessible facility"
        case .facilityStaffHarassment: "Harassment by facility staff"
        case .incorrectAccessInformation: "Incorrect access information"
        case .manipulatedRating: "Manipulated rating or review"
        case .other: "Something else"
        }
    }

    var prompt: String {
        switch self {
        case .threatOrViolence, .sexualMisconduct, .stalking, .retaliation:
            "Tell us what happened, when it happened, and whether you are currently safe."
        case .dangerousPlay:
            "Describe the play and what made it reckless or intentional. Ordinary soccer contact is not a violation."
        case .unsafeFieldCondition:
            "Describe the condition, where it was, and whether anyone was injured. Please do not include diagnoses or medical records."
        case .fraudOrImpersonation, .manipulatedRating:
            "Describe what appeared false or manipulated and where you saw it."
        default:
            "Tell us what happened and include the game or approximate time if relevant."
        }
    }

    static func available(for subject: SafetySubjectType) -> [SafetyReportCategory] {
        switch subject {
        case .user:
            [.harassment, .discrimination, .threatOrViolence, .dangerousPlay,
             .sexualMisconduct, .stalking, .fraudOrImpersonation, .suspectedUnderage,
             .weaponsOrDrugs, .privateInformation, .retaliation, .other]
        case .host:
            [.harassment, .discrimination, .threatOrViolence, .dangerousPlay,
             .sexualMisconduct, .stalking, .fraudOrImpersonation, .repeatedNoShow,
             .unsafeOrganization, .retaliation, .other]
        case .game:
            [.misleadingInformation, .unsafeOrganization, .hostAbsent, .overcapacity,
             .prohibitedBehavior, .dangerousPlay, .weaponsOrDrugs, .other]
        case .facility:
            [.unsafeFieldCondition, .facilityInaccessible, .facilityStaffHarassment,
             .incorrectAccessInformation, .weaponsOrDrugs, .other]
        case .content:
            [.harassment, .discrimination, .sexualMisconduct, .fraudOrImpersonation,
             .privateInformation, .manipulatedRating, .other]
        }
    }
}

struct SafetyReportDraft: Equatable {
    let subjectType: SafetySubjectType
    let subjectID: UUID
    let matchID: UUID?
    let category: SafetyReportCategory
    let narrative: String
    let immediateDanger: Bool
    let occurredAt: Date?
    let shouldBlockSubject: Bool
    let source: SafetyReportSource

    var trimmedNarrative: String { narrative.trimmingCharacters(in: .whitespacesAndNewlines) }

    var validationError: String? {
        if trimmedNarrative.count < 20 {
            return "Please add a few more details so the safety team can understand what happened."
        }
        if trimmedNarrative.count > 4_000 {
            return "Keep the description under 4,000 characters."
        }
        if shouldBlockSubject && subjectType != .user && subjectType != .host {
            return "Only a player or host account can be blocked."
        }
        return nil
    }
}

enum SafetyReportStatus: String, Codable, CaseIterable {
    case submitted
    case autoScreened = "auto_screened"
    case triage
    case investigating
    case waitingReporter = "waiting_reporter"
    case waitingInformation = "waiting_information"
    case actioned
    case noAction = "no_action"
    case closed
    case appealed
    case reopened

    var title: String {
        switch self {
        case .submitted, .autoScreened: "Received"
        case .triage: "In review"
        case .investigating: "Reviewing"
        case .waitingReporter: "More information needed"
        case .waitingInformation: "Reviewing information"
        case .actioned, .noAction, .closed: "Review complete"
        case .appealed: "Appeal in review"
        case .reopened: "Review reopened"
        }
    }
}

struct SafetyReportReceipt: Codable, Identifiable, Hashable {
    let id: UUID
    let caseNumber: String
    let status: SafetyReportStatus
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case caseNumber = "case_number"
        case status
        case createdAt = "created_at"
    }
}

struct ReportableSafetySubject: Codable, Identifiable, Hashable {
    let subjectType: SafetySubjectType
    let subjectID: UUID
    let displayName: String
    let subtitle: String?
    let matchID: UUID?

    var id: String { "\(subjectType.rawValue):\(subjectID.uuidString):\(matchID?.uuidString ?? "-")" }

    enum CodingKeys: String, CodingKey {
        case subjectType = "subject_type"
        case subjectID = "subject_id"
        case displayName = "display_name"
        case subtitle
        case matchID = "match_id"
    }

    var context: SafetyReportContext {
        SafetyReportContext(
            subjectType: subjectType,
            subjectID: subjectID,
            subjectDisplayName: displayName,
            matchID: matchID,
            source: .safetyCenter
        )
    }
}

// MARK: - Blocking

enum BlockSource: String, Codable {
    case direct
    case reportFlow = "report_flow"
    case moderation
}

struct UserBlock: Codable, Identifiable, Hashable {
    let blockedUserID: UUID
    let displayName: String?
    let avatarPreset: String?
    let createdAt: Date

    var id: UUID { blockedUserID }

    enum CodingKeys: String, CodingKey {
        case blockedUserID = "blocked_user_id"
        case displayName = "display_name"
        case avatarPreset = "avatar_preset"
        case createdAt = "created_at"
    }
}

enum SafetyVisibility {
    static func discoveryMatches(
        _ matches: [Match],
        currentUserID: UUID?,
        blockedUserIDs: Set<UUID>
    ) -> [Match] {
        matches.filter { match in
            guard let hostID = match.hostId, blockedUserIDs.contains(hostID) else { return true }
            return match.isJoined(by: currentUserID)
        }
    }

    static func hasSharedGameConflict(
        _ match: Match,
        currentUserID: UUID?,
        blockedUserIDs: Set<UUID>
    ) -> Bool {
        guard match.isJoined(by: currentUserID) else { return false }
        if let hostID = match.hostId, blockedUserIDs.contains(hostID) { return true }
        return match.occupied.contains { blockedUserIDs.contains($0.playerId) }
    }
}

// MARK: - Community standards and user-facing copy

enum CommunityStandard: String, CaseIterable, Identifiable {
    case violence
    case harassment
    case discrimination
    case sexualMisconduct
    case dangerousPlay
    case fraud
    case weaponsAndDrugs
    case minimumAge
    case privacy
    case retaliation
    case reliability
    case ratingsIntegrity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .violence: "No violence or credible threats"
        case .harassment: "No harassment, bullying, intimidation, or stalking"
        case .discrimination: "No discrimination or hateful conduct"
        case .sexualMisconduct: "No sexual harassment or non-consensual conduct"
        case .dangerousPlay: "Play competitively, not dangerously"
        case .fraud: "No fraud, impersonation, payment abuse, or roster manipulation"
        case .weaponsAndDrugs: "No weapons or illegal drugs at games"
        case .minimumAge: "Meet the minimum participation age"
        case .privacy: "Protect other people's private information"
        case .retaliation: "Never retaliate against someone for reporting"
        case .reliability: "Do not repeatedly abandon games or hosting duties"
        case .ratingsIntegrity: "Keep ratings and reviews honest"
        }
    }

    var detail: String {
        switch self {
        case .dangerousPlay:
            "Competitive and accidental soccer contact happens. Reckless conduct and intentional violence do not belong at kickr games."
        case .retaliation:
            "Unwanted contact, intimidation, or punishment after a report is a separate violation."
        default:
            "This standard applies in the app and at kickr-arranged games."
        }
    }
}

enum SafetyCopy {
    static let confidentiality =
        "Reports are private. The person or organization you report cannot see your report or your identity through kickr."
    static let emergencyGuidance =
        "If anyone is in immediate danger or needs urgent medical help, contact 911 or the appropriate local emergency service first. Submitting a report to kickr does not contact emergency responders."
    static let noGuarantee =
        "kickr reviews reports and may take action, but does not provide emergency response, medical care, background screening, or on-site security."
    static let sharedGameWarning =
        "Someone you blocked is already booked in this game. Your booking has not changed. You can keep your place, leave under the normal policy, or ask kickr to review safe separation options."
    static let paidSharedGameWarning =
        "Someone you blocked is already booked in this game. Your paid spot has not changed. You can keep the booking, cancel under the normal policy, or ask kickr to review safe separation options."
}

struct SafetyNotificationCopy: Equatable {
    let title: String
    let body: String

    static let reportUpdate = SafetyNotificationCopy(
        title: "Safety report update",
        body: "There is an update to your kickr safety report."
    )
    static let accountUpdate = SafetyNotificationCopy(
        title: "kickr account update",
        body: "There is an update to your kickr account."
    )
}

// MARK: - Moderation and appeals

enum ModerationSeverity: String, Codable, CaseIterable {
    case s0
    case s1
    case s2
    case s3
}

struct ModerationReport: Codable, Identifiable, Hashable {
    let id: UUID
    let caseNumber: String
    let subjectType: SafetySubjectType
    let subjectID: UUID
    let matchID: UUID?
    let category: SafetyReportCategory
    let normalizedCategory: String?
    let description: String
    let immediateDanger: Bool
    let status: SafetyReportStatus
    let severity: ModerationSeverity
    let createdAt: Date
    let assignedModeratorID: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case caseNumber = "case_number"
        case subjectType = "subject_type"
        case subjectID = "subject_id"
        case matchID = "match_id"
        case category
        case normalizedCategory = "normalized_category"
        case description
        case immediateDanger = "immediate_danger"
        case status
        case severity
        case createdAt = "created_at"
        case assignedModeratorID = "assigned_moderator_id"
    }
}

enum ModerationActionType: String, Codable, CaseIterable, Identifiable {
    case educationalMessage = "educational_message"
    case warning
    case contentRemoval = "content_removal"
    case hostingHold = "hosting_hold"
    case joinHold = "join_hold"
    case socialRestriction = "social_restriction"
    case temporarySuspension = "temporary_suspension"
    case permanentBan = "permanent_ban"
    case facilityRestriction = "facility_restriction"
    case noAction = "no_action"

    var id: String { rawValue }
    var isMaterial: Bool {
        [.hostingHold, .joinHold, .temporarySuspension, .permanentBan, .facilityRestriction].contains(self)
    }
}

enum ModerationScope: String, Codable, CaseIterable, Identifiable {
    case hosting
    case joining
    case social
    case content
    case account
    case facility

    var id: String { rawValue }
}

enum ModerationActionStatus: String, Codable {
    case active
    case expired
    case reversed
}

struct ModerationActionDraft: Equatable {
    let type: ModerationActionType
    let scope: ModerationScope
    let reasonCode: String
    let internalRationale: String
    let userVisibleReason: String?
    let isInterim: Bool
    let endsAt: Date?
    let reviewAt: Date?

    var validationError: String? {
        if reasonCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "A structured reason is required."
        }
        if internalRationale.trimmingCharacters(in: .whitespacesAndNewlines).count < 20 {
            return "Add an internal rationale for the audit record."
        }
        if isInterim && endsAt == nil && reviewAt == nil {
            return "Interim actions require an expiration or review date."
        }
        if type == .permanentBan && isInterim {
            return "A permanent ban cannot be marked interim."
        }
        return nil
    }
}

struct ModerationAction: Codable, Identifiable, Hashable {
    let id: UUID
    let reportID: UUID?
    let subjectUserID: UUID?
    let facilityID: UUID?
    let type: ModerationActionType
    let scope: ModerationScope
    let startsAt: Date
    let endsAt: Date?
    let reviewAt: Date?
    let userVisibleReason: String?
    let status: ModerationActionStatus
    let appealDeadline: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case reportID = "report_id"
        case subjectUserID = "subject_user_id"
        case facilityID = "facility_id"
        case type = "action_type"
        case scope
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case reviewAt = "review_at"
        case userVisibleReason = "user_visible_reason"
        case status
        case appealDeadline = "appeal_deadline"
    }

    var canAppeal: Bool {
        type.isMaterial && status == .active && (appealDeadline.map { $0 > Date() } ?? false)
    }
}

enum ModerationAppealStatus: String, Codable {
    case submitted
    case reviewing
    case upheld
    case modified
    case reversed
    case closed
}

struct ModerationAppeal: Codable, Identifiable, Hashable {
    let id: UUID
    let actionID: UUID
    let status: ModerationAppealStatus
    let submittedAt: Date
    let decisionAt: Date?
    let userVisibleDecision: String?

    enum CodingKeys: String, CodingKey {
        case id
        case actionID = "action_id"
        case status
        case submittedAt = "submitted_at"
        case decisionAt = "decision_at"
        case userVisibleDecision = "user_visible_decision"
    }
}
