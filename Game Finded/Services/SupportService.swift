import Foundation
import Supabase

@MainActor
struct SupportService: SupportServicing {
    private let client = SupabaseManager.shared.client

    func fetchMyCases() async throws -> [SupportCase] {
        try await client
            .rpc("list_my_support_cases")
            .execute()
            .value
    }

    func fetchCaseDetail(caseID: UUID) async throws -> SupportCaseDetail {
        try await client
            .rpc("get_my_support_case", params: CaseIDParams(p_case_id: caseID))
            .execute()
            .value
    }

    func createCase(_ draft: SupportCaseDraft, idempotencyKey: UUID) async throws -> SupportCase {
        try await client
            .rpc("create_support_case", params: CreateParams(
                p_idempotency_key: idempotencyKey,
                p_category: draft.category.rawValue,
                p_subject: draft.subject,
                p_description: draft.description,
                p_immediate_danger: draft.immediateDanger,
                p_occurred_at: draft.occurredAt.map(Self.iso8601),
                p_emergency_services_contacted: draft.emergencyServicesContacted,
                p_match_id: draft.context.matchID,
                p_facility_id: draft.context.facilityID,
                p_payment_id: draft.context.paymentID,
                p_booking_status: draft.context.bookingStatus,
                p_source_surface: draft.context.sourceSurface.rawValue,
                p_platform: "ios"
            ))
            .execute()
            .value
    }

    func sendMessage(caseID: UUID, message: String, idempotencyKey: UUID) async throws -> SupportCaseEvent {
        try await client
            .rpc("add_support_case_message", params: MessageParams(
                p_case_id: caseID,
                p_message: message,
                p_idempotency_key: idempotencyKey
            ))
            .execute()
            .value
    }

    func reopenCase(caseID: UUID, reason: String) async throws -> SupportCase {
        try await client
            .rpc("reopen_support_case", params: ReopenParams(
                p_case_id: caseID,
                p_reason: reason
            ))
            .execute()
            .value
    }

    func fetchOperationsQueue() async throws -> [SupportOperationsCase] {
        try await client
            .rpc("list_support_operations_queue")
            .execute()
            .value
    }

    func fetchOperationsCaseDetail(caseID: UUID) async throws -> SupportOperationsCaseDetail {
        try await client
            .rpc("get_support_operations_case", params: CaseIDParams(p_case_id: caseID))
            .execute()
            .value
    }

    func performOperation(caseID: UUID, action: SupportCaseOperation) async throws -> SupportOperationsCase {
        let payload: OperationPayload
        switch action {
        case .assignToMe:
            payload = OperationPayload(action: "assign_self")
        case .setStatus(let status):
            payload = OperationPayload(action: "set_status", value: status.rawValue)
        case .setSeverity(let severity):
            payload = OperationPayload(action: "set_severity", value: severity.rawValue)
        case .escalate:
            payload = OperationPayload(action: "escalate")
        case .userMessage(let message):
            payload = OperationPayload(action: "user_message", message: message)
        case .internalNote(let note):
            payload = OperationPayload(action: "internal_note", message: note)
        }

        return try await client
            .rpc("operate_support_case", params: OperationParams(
                p_case_id: caseID,
                p_action: payload.action,
                p_value: payload.value,
                p_message: payload.message,
                p_idempotency_key: UUID()
            ))
            .execute()
            .value
    }

    private static func iso8601(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private struct CaseIDParams: Encodable {
        let p_case_id: UUID
    }

    private struct CreateParams: Encodable {
        let p_idempotency_key: UUID
        let p_category: String
        let p_subject: String
        let p_description: String
        let p_immediate_danger: Bool
        let p_occurred_at: String?
        let p_emergency_services_contacted: Bool?
        let p_match_id: UUID?
        let p_facility_id: UUID?
        let p_payment_id: UUID?
        let p_booking_status: String?
        let p_source_surface: String
        let p_platform: String
    }

    private struct MessageParams: Encodable {
        let p_case_id: UUID
        let p_message: String
        let p_idempotency_key: UUID
    }

    private struct ReopenParams: Encodable {
        let p_case_id: UUID
        let p_reason: String
    }

    private struct OperationParams: Encodable {
        let p_case_id: UUID
        let p_action: String
        let p_value: String?
        let p_message: String?
        let p_idempotency_key: UUID
    }

    private struct OperationPayload {
        let action: String
        let value: String?
        let message: String?

        init(action: String, value: String? = nil, message: String? = nil) {
            self.action = action
            self.value = value
            self.message = message
        }
    }
}
