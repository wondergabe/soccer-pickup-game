//
//  SafetyMocks.swift
//  Game FindedTests
//
//  Recording safety-service mock used by reporting, blocking, moderation, and
//  appeal view-model tests.
//

import Foundation
@testable import Game_Finded

@MainActor
final class MockSafetyService: SafetyServicing {
    var subjectsResult: Result<[ReportableSafetySubject], Error> = .success([])
    var receiptsResult: Result<[SafetyReportReceipt], Error> = .success([])
    var blocksResult: Result<[UserBlock], Error> = .success([])
    var submitResult: Result<SafetyReportReceipt, Error> = .failure(TestError.notStubbed)
    var blockResult: Result<UserBlock, Error> = .failure(TestError.notStubbed)
    var moderatorAccessResult: Result<Bool, Error> = .success(false)
    var queueResult: Result<[ModerationReport], Error> = .success([])
    var actionResult: Result<ModerationAction, Error> = .failure(TestError.notStubbed)
    var appealableResult: Result<[ModerationAction], Error> = .success([])
    var appealResult: Result<ModerationAppeal, Error> = .failure(TestError.notStubbed)
    var mutationError: Error?

    private(set) var submitCalls: [(draft: SafetyReportDraft, idempotencyKey: UUID)] = []
    private(set) var blockCalls: [(userID: UUID, source: BlockSource)] = []
    private(set) var unblockCalls: [UUID] = []
    private(set) var claimCalls: [UUID] = []
    private(set) var actionCalls: [
        (reportID: UUID, draft: ModerationActionDraft, idempotencyKey: UUID)
    ] = []
    private(set) var reversalCalls: [(actionID: UUID, reason: String)] = []
    private(set) var appealCalls: [(actionID: UUID, statement: String, idempotencyKey: UUID)] = []

    func fetchReportableSubjects() async throws -> [ReportableSafetySubject] {
        try subjectsResult.get()
    }

    func fetchMyReportReceipts() async throws -> [SafetyReportReceipt] {
        try receiptsResult.get()
    }

    func fetchMyBlocks() async throws -> [UserBlock] {
        try blocksResult.get()
    }

    func submitReport(_ draft: SafetyReportDraft, idempotencyKey: UUID) async throws -> SafetyReportReceipt {
        submitCalls.append((draft, idempotencyKey))
        return try submitResult.get()
    }

    func blockUser(_ userID: UUID, source: BlockSource) async throws -> UserBlock {
        blockCalls.append((userID, source))
        return try blockResult.get()
    }

    func unblockUser(_ userID: UUID) async throws {
        unblockCalls.append(userID)
        if let mutationError { throw mutationError }
    }

    func canModerate() async throws -> Bool {
        try moderatorAccessResult.get()
    }

    func fetchModerationQueue() async throws -> [ModerationReport] {
        try queueResult.get()
    }

    func claimReport(_ reportID: UUID) async throws {
        claimCalls.append(reportID)
        if let mutationError { throw mutationError }
    }

    func applyAction(
        reportID: UUID,
        draft: ModerationActionDraft,
        idempotencyKey: UUID
    ) async throws -> ModerationAction {
        actionCalls.append((reportID, draft, idempotencyKey))
        return try actionResult.get()
    }

    func reverseAction(actionID: UUID, reason: String) async throws -> ModerationAction {
        reversalCalls.append((actionID, reason))
        return try actionResult.get()
    }

    func fetchMyAppealableActions() async throws -> [ModerationAction] {
        try appealableResult.get()
    }

    func submitAppeal(actionID: UUID, statement: String, idempotencyKey: UUID) async throws -> ModerationAppeal {
        appealCalls.append((actionID, statement, idempotencyKey))
        return try appealResult.get()
    }
}
