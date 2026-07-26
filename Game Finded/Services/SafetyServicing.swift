//
//  SafetyServicing.swift
//  Game Finded
//
//  Player-safe and moderator-protected safety operations. Sensitive writes are
//  implemented by permission-checked server RPCs.
//

import Foundation

protocol SafetyServicing {
    func fetchReportableSubjects() async throws -> [ReportableSafetySubject]
    func fetchMyReportReceipts() async throws -> [SafetyReportReceipt]
    func fetchMyBlocks() async throws -> [UserBlock]
    func submitReport(_ draft: SafetyReportDraft, idempotencyKey: UUID) async throws -> SafetyReportReceipt
    func blockUser(_ userID: UUID, source: BlockSource) async throws -> UserBlock
    func unblockUser(_ userID: UUID) async throws

    func canModerate() async throws -> Bool
    func fetchModerationQueue() async throws -> [ModerationReport]
    func claimReport(_ reportID: UUID) async throws
    func applyAction(
        reportID: UUID,
        draft: ModerationActionDraft,
        idempotencyKey: UUID
    ) async throws -> ModerationAction
    func reverseAction(actionID: UUID, reason: String) async throws -> ModerationAction

    func fetchMyAppealableActions() async throws -> [ModerationAction]
    func submitAppeal(actionID: UUID, statement: String, idempotencyKey: UUID) async throws -> ModerationAppeal
}
