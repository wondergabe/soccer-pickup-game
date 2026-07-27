//
//  FacilityAdminService.swift
//  Game Finded
//
//  Supabase-backed implementation of the facility-operator surface.
//  Each method calls a scoped RPC; the server enforces manager/admin access
//  via assert_can_manage_facility, so the client is never trusted. The
//  single-row RPCs (`facility_dashboard`, `facility_earnings_summary`) return a
//  one-element set over PostgREST, so we decode an array and take the first row.
//

import Foundation
import Supabase

struct FacilityAdminService: FacilityAdminServicing {
    private let client = SupabaseManager.shared.client

    func managedFacilities() async throws -> [Facility] {
        try await client
            .rpc("list_managed_facilities")
            .execute()
            .value
    }

    func facilityManagerAssignments() async throws -> [FacilityManagerAssignment] {
        try await client
            .rpc("admin_list_facility_managers")
            .execute()
            .value
    }

    func approveFacilityManager(email: String, facilityId: UUID) async throws {
        try await client
            .rpc(
                "admin_add_manager",
                params: ManagerApprovalParam(
                    p_email: email,
                    p_facility_id: facilityId,
                    p_role: "manager"
                )
            )
            .execute()
    }

    func dashboard(facilityId: UUID) async throws -> FacilityDashboard {
        let rows: [FacilityDashboard] = try await client
            .rpc("facility_dashboard", params: FacilityParam(p_facility_id: facilityId))
            .execute()
            .value
        guard let row = rows.first else { throw FacilityAdminError.noData }
        return row
    }

    func earnings(facilityId: UUID, period: EarningsPeriod) async throws -> FacilityEarnings {
        let rows: [FacilityEarnings] = try await client
            .rpc("facility_earnings_summary",
                 params: EarningsParam(p_facility_id: facilityId, p_period: period.rawValue))
            .execute()
            .value
        guard let row = rows.first else { throw FacilityAdminError.noData }
        return row
    }

    func utilization(facilityId: UUID, weeks: Int) async throws -> [FacilityUtilizationBucket] {
        try await client
            .rpc("facility_utilization",
                 params: UtilizationParam(p_facility_id: facilityId, p_weeks: weeks))
            .execute()
            .value
    }

    func residencyCandidates(facilityId: UUID) async throws -> [ResidencyCandidate] {
        try await client
            .rpc("detect_residency_candidates",
                 params: FacilityParam(p_facility_id: facilityId))
            .execute()
            .value
    }

    func recurringGameSeries(facilityId: UUID) async throws -> [RecurringGameSeries] {
        try await client
            .rpc("list_residencies", params: FacilityParam(p_facility_id: facilityId))
            .execute()
            .value
    }

    func approveResidency(facilityId: UUID, sourceMatchId: UUID) async throws {
        try await client
            .rpc("approve_residency_candidate",
                 params: ApprovalParam(
                    p_facility_id: facilityId,
                    p_source_match_id: sourceMatchId
                 ))
            .execute()
    }

    func endResidency(id: UUID) async throws {
        try await client
            .rpc("end_residency", params: ResidencyParam(p_residency_id: id))
            .execute()
    }

    // MARK: - Encodable RPC params (snake_case to match the function signatures)

    private struct FacilityParam: Encodable { let p_facility_id: UUID }
    private struct EarningsParam: Encodable { let p_facility_id: UUID; let p_period: String }
    private struct UtilizationParam: Encodable { let p_facility_id: UUID; let p_weeks: Int }
    private struct ApprovalParam: Encodable { let p_facility_id: UUID; let p_source_match_id: UUID }
    private struct ResidencyParam: Encodable { let p_residency_id: UUID }
    private struct ManagerApprovalParam: Encodable {
        let p_email: String
        let p_facility_id: UUID
        let p_role: String
    }
}

/// The single-row reporting RPCs always return a row for a facility the caller
/// can manage; an empty set means the facility vanished (or a race). Surfaced as
/// a friendly error by the view model rather than a crash.
enum FacilityAdminError: LocalizedError {
    case noData

    var errorDescription: String? {
        switch self {
        case .noData: "That facility's data isn't available right now."
        }
    }
}
