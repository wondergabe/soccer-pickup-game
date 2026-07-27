import Foundation
@testable import Game_Finded

@MainActor
final class MockSupportService: SupportServicing {
    var casesResult: Result<[SupportCase], Error> = .success([])
    var detailResult: Result<SupportCaseDetail, Error> = .failure(TestError.notStubbed)
    var createResult: Result<SupportCase, Error> = .failure(TestError.notStubbed)
    var messageResult: Result<SupportCaseEvent, Error> = .failure(TestError.notStubbed)
    var reopenResult: Result<SupportCase, Error> = .failure(TestError.notStubbed)
    var operationsResult: Result<[SupportOperationsCase], Error> = .success([])
    var operationsDetailResult: Result<SupportOperationsCaseDetail, Error> = .failure(TestError.notStubbed)
    var operationResult: Result<SupportOperationsCase, Error> = .failure(TestError.notStubbed)

    private(set) var fetchCasesCallCount = 0
    private(set) var detailCaseIDs: [UUID] = []
    private(set) var createCalls: [(draft: SupportCaseDraft, idempotencyKey: UUID)] = []
    private(set) var messageCalls: [(caseID: UUID, message: String, idempotencyKey: UUID)] = []
    private(set) var reopenCalls: [(caseID: UUID, reason: String)] = []
    private(set) var operationsFetchCallCount = 0
    private(set) var operationsDetailCaseIDs: [UUID] = []
    private(set) var operationCalls: [(caseID: UUID, action: SupportCaseOperation)] = []

    func fetchMyCases() async throws -> [SupportCase] {
        fetchCasesCallCount += 1
        return try casesResult.get()
    }

    func fetchCaseDetail(caseID: UUID) async throws -> SupportCaseDetail {
        detailCaseIDs.append(caseID)
        return try detailResult.get()
    }

    func createCase(_ draft: SupportCaseDraft, idempotencyKey: UUID) async throws -> SupportCase {
        createCalls.append((draft, idempotencyKey))
        return try createResult.get()
    }

    func sendMessage(caseID: UUID, message: String, idempotencyKey: UUID) async throws -> SupportCaseEvent {
        messageCalls.append((caseID, message, idempotencyKey))
        return try messageResult.get()
    }

    func reopenCase(caseID: UUID, reason: String) async throws -> SupportCase {
        reopenCalls.append((caseID, reason))
        return try reopenResult.get()
    }

    func fetchOperationsQueue() async throws -> [SupportOperationsCase] {
        operationsFetchCallCount += 1
        return try operationsResult.get()
    }

    func fetchOperationsCaseDetail(caseID: UUID) async throws -> SupportOperationsCaseDetail {
        operationsDetailCaseIDs.append(caseID)
        return try operationsDetailResult.get()
    }

    func performOperation(caseID: UUID, action: SupportCaseOperation) async throws -> SupportOperationsCase {
        operationCalls.append((caseID, action))
        return try operationResult.get()
    }
}
