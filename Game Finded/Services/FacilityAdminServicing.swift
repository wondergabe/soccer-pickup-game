//
//  FacilityAdminServicing.swift
//  Game Finded
//
//  Contract for the facility-operator surface: reporting plus the narrow,
//  demand-backed weekly-game approval workflow. Every call maps to a SECURITY
//  DEFINER RPC that restricts access to managers (role = 'manager') or admins.
//  General field, pricing, and availability writes remain in getkickr.com.
//

import Foundation

/// A trailing reporting window for earnings, matching the RPC's `p_period` arg.
enum EarningsPeriod: String, CaseIterable, Hashable {
    case week
    case month
    case quarter

    var label: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .quarter: "Quarter"
        }
    }
}

protocol FacilityAdminServicing {
    /// Facilities the current user manages (or all, for an admin), name-sorted.
    /// Empty for a player who manages nothing — the caller uses that to decide
    /// whether to surface the Facility section at all.
    func managedFacilities() async throws -> [Facility]

    /// Admin-only list of every owner-approved facility assignment.
    func facilityManagerAssignments() async throws -> [FacilityManagerAssignment]

    /// Admin-only, idempotent approval of a registered account as a manager for
    /// one explicit facility.
    func approveFacilityManager(email: String, facilityId: UUID) async throws

    /// At-a-glance dashboard metrics for one facility.
    func dashboard(facilityId: UUID) async throws -> FacilityDashboard

    /// Dollarized earnings for one facility over a trailing period.
    func earnings(facilityId: UUID, period: EarningsPeriod) async throws -> FacilityEarnings

    /// Per-field hour-of-week utilization buckets over the trailing `weeks`.
    func utilization(facilityId: UUID, weeks: Int) async throws -> [FacilityUtilizationBucket]

    /// Server-detected repeat high-fill games that are safe to promote weekly.
    func residencyCandidates(facilityId: UUID) async throws -> [ResidencyCandidate]

    /// Active or paused weekly series at this facility.
    func recurringGameSeries(facilityId: UUID) async throws -> [RecurringGameSeries]

    /// Manager approval. The server revalidates the candidate before creating it.
    func approveResidency(facilityId: UUID, sourceMatchId: UUID) async throws

    /// Stops future generation while preserving already-purchased occurrences.
    func endResidency(id: UUID) async throws
}
