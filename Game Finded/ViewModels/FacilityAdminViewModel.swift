//
//  FacilityAdminViewModel.swift
//  Game Finded
//
//  Presentation state for one facility's read-only operator dashboard: KPIs,
//  earnings for a selected period, and a utilization summary. The dashboard read
//  is authoritative (its failure fails the screen); earnings and utilization are
//  best-effort secondary reads, so a partial backend hiccup still shows KPIs.
//  All I/O is delegated to an injected FacilityAdminServicing for testability.
//

import Foundation
import Observation

@MainActor
@Observable
final class FacilityAdminViewModel {

    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    let facility: Facility

    private(set) var state: LoadState = .loading
    private(set) var dashboard: FacilityDashboard?
    private(set) var earnings: FacilityEarnings?
    private(set) var utilization = FacilityUtilizationSummary(buckets: [])
    /// One-off alert copy for a failed period switch (KPIs stay put).
    var actionError: String?

    /// Selected earnings window. Changing it reloads earnings only.
    private(set) var period: EarningsPeriod = .month

    private let facilityService: FacilityAdminServicing
    private let utilizationWeeks: Int

    init(
        facility: Facility,
        facilityService: FacilityAdminServicing = FacilityAdminService(),
        utilizationWeeks: Int = 4
    ) {
        self.facility = facility
        self.facilityService = facilityService
        self.utilizationWeeks = utilizationWeeks
    }

    // MARK: - Loading

    func load() async {
        state = .loading
        do {
            // Primary read — if the dashboard can't load, the screen is an error.
            dashboard = try await facilityService.dashboard(facilityId: facility.id)

            // Secondary reads are best-effort: a failure here must not blank the
            // KPIs the operator already got.
            earnings = try? await facilityService.earnings(facilityId: facility.id, period: period)
            let buckets = (try? await facilityService.utilization(
                facilityId: facility.id, weeks: utilizationWeeks)) ?? []
            utilization = FacilityUtilizationSummary(buckets: buckets)

            state = .loaded
        } catch {
            state = .error(friendly(error))
        }
    }

    /// Switch the earnings window without disturbing the rest of the dashboard.
    func selectPeriod(_ newPeriod: EarningsPeriod) async {
        guard newPeriod != period else { return }
        period = newPeriod
        do {
            earnings = try await facilityService.earnings(facilityId: facility.id, period: newPeriod)
        } catch {
            actionError = "Couldn't load \(newPeriod.label.lowercased()) earnings. Try again."
        }
    }

    // MARK: - Error copy

    private func friendly(_ error: Error) -> String {
        if let facilityError = error as? FacilityAdminError {
            return facilityError.errorDescription ?? "Something went wrong."
        }
        return "Couldn't load this facility's dashboard. Pull to try again."
    }
}
