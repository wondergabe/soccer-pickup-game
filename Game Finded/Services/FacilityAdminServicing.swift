//
//  FacilityAdminServicing.swift
//  Game Finded
//
//  Contract for the read-only facility-operator surface: which facilities the
//  signed-in user manages, and each facility's dashboard, earnings, and
//  utilization. Every call maps to a SECURITY DEFINER reporting RPC that RLS
//  restricts to managers (role = 'manager') or admins. Read-only by design —
//  facility writes live in the getkickr.com portal, not the app.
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

    /// At-a-glance dashboard metrics for one facility.
    func dashboard(facilityId: UUID) async throws -> FacilityDashboard

    /// Dollarized earnings for one facility over a trailing period.
    func earnings(facilityId: UUID, period: EarningsPeriod) async throws -> FacilityEarnings

    /// Per-field hour-of-week utilization buckets over the trailing `weeks`.
    func utilization(facilityId: UUID, weeks: Int) async throws -> [FacilityUtilizationBucket]
}
