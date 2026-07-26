import Foundation

@MainActor
protocol SupportServicing {
    func fetchMyCases() async throws -> [SupportCase]
    func fetchCaseDetail(caseID: UUID) async throws -> SupportCaseDetail
    func createCase(_ draft: SupportCaseDraft, idempotencyKey: UUID) async throws -> SupportCase
    func sendMessage(caseID: UUID, message: String, idempotencyKey: UUID) async throws -> SupportCaseEvent
    func reopenCase(caseID: UUID, reason: String) async throws -> SupportCase

    /// Protected operational contracts. The server accepts these only from an
    /// active support/safety/admin role and returns minimum queue context.
    func fetchOperationsQueue() async throws -> [SupportOperationsCase]
    func fetchOperationsCaseDetail(caseID: UUID) async throws -> SupportOperationsCaseDetail
    func performOperation(caseID: UUID, action: SupportCaseOperation) async throws -> SupportOperationsCase
}
