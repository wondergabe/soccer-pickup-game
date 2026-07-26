//
//  FacilityAdminViewModel.swift
//  Game Finded
//
//  Presentation state for one facility's operator dashboard: KPIs, player sales,
//  utilization, and manager-approved weekly games. The dashboard read
//  is authoritative (its failure fails the screen); sales and utilization are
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
    private(set) var residencyCandidates: [ResidencyCandidate] = []
    private(set) var recurringSeries: [RecurringGameSeries] = []
    private(set) var residencyActionId: UUID?
    /// One-off alert copy for a failed period switch (KPIs stay put).
    var actionError: String?

    /// Selected player-sales window. Changing it reloads that report only.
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
            residencyCandidates = (try? await facilityService.residencyCandidates(
                facilityId: facility.id)) ?? []
            recurringSeries = (try? await facilityService.recurringGameSeries(
                facilityId: facility.id)) ?? []

            state = .loaded
        } catch {
            state = .error(friendly(error))
        }
    }

    /// Switch the player-sales window without disturbing the rest of the dashboard.
    func selectPeriod(_ newPeriod: EarningsPeriod) async {
        guard newPeriod != period else { return }
        period = newPeriod
        do {
            earnings = try await facilityService.earnings(facilityId: facility.id, period: newPeriod)
        } catch {
            actionError = "Couldn't load \(newPeriod.label.lowercased()) player sales. Try again."
        }
    }

    // MARK: - Weekly games

    func approve(_ candidate: ResidencyCandidate) async {
        guard residencyActionId == nil else { return }
        residencyActionId = candidate.id
        defer { residencyActionId = nil }
        do {
            try await facilityService.approveResidency(
                facilityId: facility.id,
                sourceMatchId: candidate.sourceMatchId
            )
            try await reloadRecurringGames()
        } catch {
            actionError = "Couldn't make this game weekly. It may no longer qualify or the field time may be unavailable."
        }
    }

    func end(_ series: RecurringGameSeries) async {
        guard residencyActionId == nil else { return }
        residencyActionId = series.id
        defer { residencyActionId = nil }
        do {
            try await facilityService.endResidency(id: series.id)
            try await reloadRecurringGames()
        } catch {
            actionError = "Couldn't end this weekly series. Try again."
        }
    }

    private func reloadRecurringGames() async throws {
        residencyCandidates = try await facilityService.residencyCandidates(
            facilityId: facility.id
        )
        recurringSeries = try await facilityService.recurringGameSeries(
            facilityId: facility.id
        )
    }

    // MARK: - Error copy

    private func friendly(_ error: Error) -> String {
        if let facilityError = error as? FacilityAdminError {
            return facilityError.errorDescription ?? "Something went wrong."
        }
        return "Couldn't load this facility's dashboard. Pull to try again."
    }
}
