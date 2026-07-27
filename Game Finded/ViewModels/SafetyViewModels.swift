//
//  SafetyViewModels.swift
//  Game Finded
//
//  Observable, injected presentation state for player reports/blocks, appeals,
//  and the permission-gated moderation queue.
//

import Foundation
import Observation

@MainActor
@Observable
final class SafetyReportViewModel {
    let context: SafetyReportContext
    var category: SafetyReportCategory
    var narrative = ""
    var immediateDanger = false
    var occurredAt: Date?
    var shouldBlockSubject = false
    private(set) var showsEmergencyGuidance = false
    private(set) var isSubmitting = false
    private(set) var receipt: SafetyReportReceipt?
    var actionError: String?

    private let service: SafetyServicing
    private let idempotencyKey = UUID()
    private var emergencyGuidanceAcknowledged = false

    init(context: SafetyReportContext, service: SafetyServicing? = nil) {
        self.context = context
        self.service = service ?? SafetyService()
        self.category = SafetyReportCategory.available(for: context.subjectType).first ?? .other
    }

    var availableCategories: [SafetyReportCategory] {
        SafetyReportCategory.available(for: context.subjectType)
    }

    var canBlock: Bool {
        context.subjectType == .user || context.subjectType == .host
    }

    var draft: SafetyReportDraft {
        SafetyReportDraft(
            subjectType: context.subjectType,
            subjectID: context.subjectID,
            matchID: context.matchID,
            category: category,
            narrative: narrative,
            immediateDanger: immediateDanger,
            occurredAt: occurredAt,
            shouldBlockSubject: canBlock && shouldBlockSubject,
            source: context.source
        )
    }

    @discardableResult
    func prepareForReview() -> Bool {
        actionError = nil
        let draft = draft
        if let validationError = draft.validationError {
            actionError = validationError
            return false
        }
        if immediateDanger && !emergencyGuidanceAcknowledged {
            showsEmergencyGuidance = true
            return false
        }
        return true
    }

    func submit() async {
        guard prepareForReview() else { return }
        let draft = draft
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            receipt = try await service.submitReport(draft, idempotencyKey: idempotencyKey)
            Haptics.success()
        } catch {
            actionError = "Your report wasn't submitted. Your draft is still here—please try again."
            Haptics.warning()
        }
    }

    func acknowledgeEmergencyGuidance() {
        emergencyGuidanceAcknowledged = true
        showsEmergencyGuidance = false
    }

    func dismissEmergencyGuidance() {
        showsEmergencyGuidance = false
    }
}

@MainActor
@Observable
final class SafetyCenterViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var reportableSubjects: [ReportableSafetySubject] = []
    private(set) var receipts: [SafetyReportReceipt] = []
    private(set) var blocks: [UserBlock] = []
    private(set) var appealableActions: [ModerationAction] = []
    private(set) var canModerate = false
    private(set) var lastAppeal: ModerationAppeal?
    var actionError: String?

    private let service: SafetyServicing
    private var appealKeys: [UUID: UUID] = [:]

    init(service: SafetyServicing? = nil) {
        self.service = service ?? SafetyService()
    }

    var blockedUserIDs: Set<UUID> { Set(blocks.map(\.blockedUserID)) }

    func load() async {
        state = .loading
        do {
            async let subjects = service.fetchReportableSubjects()
            async let receipts = service.fetchMyReportReceipts()
            async let blocks = service.fetchMyBlocks()
            async let actions = service.fetchMyAppealableActions()
            async let moderationAccess = service.canModerate()
            self.reportableSubjects = try await subjects
            self.receipts = try await receipts
            self.blocks = try await blocks
            self.appealableActions = (try? await actions) ?? []
            self.canModerate = (try? await moderationAccess) ?? false
            state = .loaded
        } catch {
            state = .error("Couldn't load your safety settings. Pull to try again.")
        }
    }

    func block(userID: UUID, source: BlockSource) async {
        do {
            let block = try await service.blockUser(userID, source: source)
            blocks.removeAll { $0.blockedUserID == userID }
            blocks.append(block)
            Haptics.success()
        } catch {
            actionError = "Couldn't block this player. Try again."
            Haptics.warning()
        }
    }

    func unblock(userID: UUID) async {
        do {
            try await service.unblockUser(userID)
            blocks.removeAll { $0.blockedUserID == userID }
            Haptics.success()
        } catch {
            actionError = "Couldn't unblock this player. Try again."
            Haptics.warning()
        }
    }

    func submitAppeal(actionID: UUID, statement: String) async {
        let trimmed = statement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 20 else {
            actionError = "Please add enough detail for the reviewer to understand your appeal."
            return
        }
        let key = appealKeys[actionID] ?? UUID()
        appealKeys[actionID] = key
        do {
            lastAppeal = try await service.submitAppeal(
                actionID: actionID,
                statement: trimmed,
                idempotencyKey: key
            )
            appealableActions.removeAll { $0.id == actionID }
            Haptics.success()
        } catch {
            actionError = "Your appeal wasn't submitted. Please try again."
            Haptics.warning()
        }
    }
}

@MainActor
@Observable
final class ModerationViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case unauthorized
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var reports: [ModerationReport] = []
    private(set) var activeActions: [ModerationAction] = []
    var actionError: String?

    private let service: SafetyServicing
    private var actionKeys: [UUID: UUID] = [:]

    init(service: SafetyServicing? = nil) {
        self.service = service ?? SafetyService()
    }

    func load() async {
        state = .loading
        do {
            guard try await service.canModerate() else {
                state = .unauthorized
                return
            }
            reports = try await service.fetchModerationQueue()
            state = .loaded
        } catch {
            state = .error("Couldn't load the safety review queue. Pull to try again.")
        }
    }

    func claim(_ report: ModerationReport) async {
        actionError = nil
        do {
            try await service.claimReport(report.id)
            await load()
        } catch {
            actionError = "Couldn't claim this review. It may already belong to another moderator."
        }
    }

    func apply(_ draft: ModerationActionDraft, to report: ModerationReport) async {
        actionError = nil
        if let validationError = draft.validationError {
            actionError = validationError
            return
        }
        do {
            let key = actionKeys[report.id] ?? UUID()
            actionKeys[report.id] = key
            let action = try await service.applyAction(
                reportID: report.id,
                draft: draft,
                idempotencyKey: key
            )
            activeActions.removeAll { $0.id == action.id }
            activeActions.append(action)
            await load()
        } catch {
            actionError = "Couldn't apply this moderation action. No capability was changed."
        }
    }

    func reverse(_ action: ModerationAction, reason: String) async {
        actionError = nil
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else {
            actionError = "A reversal reason is required for the audit log."
            return
        }
        do {
            let reversed = try await service.reverseAction(actionID: action.id, reason: trimmed)
            activeActions.removeAll { $0.id == reversed.id }
            activeActions.append(reversed)
        } catch {
            actionError = "Couldn't reverse this action. No capability was restored."
        }
    }
}
