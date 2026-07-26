//
//  SafetyService.swift
//  Game Finded
//
//  Supabase RPC adapter for confidential reporting, personal blocks, moderation,
//  and appeals. The app never reads raw safety tables directly.
//

import Foundation
import Supabase

struct SafetyService: SafetyServicing {
    private let client = SupabaseManager.shared.client

    func fetchReportableSubjects() async throws -> [ReportableSafetySubject] {
        try await client
            .rpc("get_my_reportable_safety_subjects")
            .execute()
            .value
    }

    func fetchMyReportReceipts() async throws -> [SafetyReportReceipt] {
        try await client
            .rpc("get_my_safety_report_receipts")
            .execute()
            .value
    }

    func fetchMyBlocks() async throws -> [UserBlock] {
        try await client
            .rpc("get_my_user_blocks")
            .execute()
            .value
    }

    func submitReport(_ draft: SafetyReportDraft, idempotencyKey: UUID) async throws -> SafetyReportReceipt {
        let rows: [SafetyReportReceipt] = try await client
            .rpc("submit_safety_report", params: SubmitReportParams(
                p_idempotency_key: idempotencyKey,
                p_subject_type: draft.subjectType.rawValue,
                p_subject_id: draft.subjectID,
                p_match_id: draft.matchID,
                p_category: draft.category.rawValue,
                p_description: draft.trimmedNarrative,
                p_immediate_danger: draft.immediateDanger,
                p_occurred_at: draft.occurredAt.map(Self.iso8601),
                p_block_subject: draft.shouldBlockSubject,
                p_source: draft.source.rawValue
            ))
            .execute()
            .value
        guard let receipt = rows.first else { throw SafetyServiceError.missingResponse }
        return receipt
    }

    func blockUser(_ userID: UUID, source: BlockSource) async throws -> UserBlock {
        let rows: [UserBlock] = try await client
            .rpc("set_user_block", params: BlockParams(
                p_blocked_user_id: userID,
                p_source: source.rawValue
            ))
            .execute()
            .value
        guard let block = rows.first else { throw SafetyServiceError.missingResponse }
        return block
    }

    func unblockUser(_ userID: UUID) async throws {
        try await client
            .rpc("remove_user_block", params: UnblockParams(p_blocked_user_id: userID))
            .execute()
    }

    func canModerate() async throws -> Bool {
        try await client
            .rpc("can_moderate_safety")
            .execute()
            .value
    }

    func fetchModerationQueue() async throws -> [ModerationReport] {
        try await client
            .rpc("get_safety_moderation_queue")
            .execute()
            .value
    }

    func claimReport(_ reportID: UUID) async throws {
        try await client
            .rpc("claim_safety_report", params: ReportIDParams(p_report_id: reportID))
            .execute()
    }

    func applyAction(
        reportID: UUID,
        draft: ModerationActionDraft,
        idempotencyKey: UUID
    ) async throws -> ModerationAction {
        guard draft.validationError == nil else { throw SafetyServiceError.invalidAction }
        let rows: [ModerationAction] = try await client
            .rpc("apply_moderation_action_idempotent", params: ApplyActionParams(
                p_report_id: reportID,
                p_idempotency_key: idempotencyKey,
                p_action_type: draft.type.rawValue,
                p_scope: draft.scope.rawValue,
                p_reason_code: draft.reasonCode,
                p_internal_rationale: draft.internalRationale,
                p_user_visible_reason: draft.userVisibleReason,
                p_is_interim: draft.isInterim,
                p_ends_at: draft.endsAt.map(Self.iso8601),
                p_review_at: draft.reviewAt.map(Self.iso8601)
            ))
            .execute()
            .value
        guard let action = rows.first else { throw SafetyServiceError.missingResponse }
        return action
    }

    func reverseAction(actionID: UUID, reason: String) async throws -> ModerationAction {
        let rows: [ModerationAction] = try await client
            .rpc("reverse_moderation_action_idempotent", params: ReverseActionParams(
                p_action_id: actionID,
                p_reason: reason
            ))
            .execute()
            .value
        guard let action = rows.first else { throw SafetyServiceError.missingResponse }
        return action
    }

    func fetchMyAppealableActions() async throws -> [ModerationAction] {
        try await client
            .rpc("get_my_appealable_actions")
            .execute()
            .value
    }

    func submitAppeal(
        actionID: UUID,
        statement: String,
        idempotencyKey: UUID
    ) async throws -> ModerationAppeal {
        let rows: [ModerationAppeal] = try await client
            .rpc("submit_moderation_appeal", params: AppealParams(
                p_action_id: actionID,
                p_statement: statement.trimmingCharacters(in: .whitespacesAndNewlines),
                p_idempotency_key: idempotencyKey
            ))
            .execute()
            .value
        guard let appeal = rows.first else { throw SafetyServiceError.missingResponse }
        return appeal
    }

    private static func iso8601(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private struct SubmitReportParams: Encodable {
        let p_idempotency_key: UUID
        let p_subject_type: String
        let p_subject_id: UUID
        let p_match_id: UUID?
        let p_category: String
        let p_description: String
        let p_immediate_danger: Bool
        let p_occurred_at: String?
        let p_block_subject: Bool
        let p_source: String
    }

    private struct BlockParams: Encodable {
        let p_blocked_user_id: UUID
        let p_source: String
    }

    private struct UnblockParams: Encodable {
        let p_blocked_user_id: UUID
    }

    private struct ApplyActionParams: Encodable {
        let p_report_id: UUID
        let p_idempotency_key: UUID
        let p_action_type: String
        let p_scope: String
        let p_reason_code: String
        let p_internal_rationale: String
        let p_user_visible_reason: String?
        let p_is_interim: Bool
        let p_ends_at: String?
        let p_review_at: String?
    }

    private struct ReportIDParams: Encodable {
        let p_report_id: UUID
    }

    private struct ReverseActionParams: Encodable {
        let p_action_id: UUID
        let p_reason: String
    }

    private struct AppealParams: Encodable {
        let p_action_id: UUID
        let p_statement: String
        let p_idempotency_key: UUID
    }
}

private enum SafetyServiceError: Error {
    case missingResponse
    case invalidAction
}
