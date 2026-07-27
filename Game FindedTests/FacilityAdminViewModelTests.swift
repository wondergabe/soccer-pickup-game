//
//  FacilityAdminViewModelTests.swift
//  Game FindedTests
//
//  FacilityAdminViewModel load paths (primary dashboard vs. best-effort earnings
//  / utilization), period switching, and FacilityUtilizationSummary derivation.
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct FacilityAdminViewModelTests {

    private func makeVM(
        _ service: MockFacilityAdminService,
        weeks: Int = 4
    ) -> FacilityAdminViewModel {
        FacilityAdminViewModel(facility: Fixtures.facility(name: "Castle Rock Indoor"),
                               facilityService: service,
                               utilizationWeeks: weeks)
    }

    // MARK: Happy path

    @Test func load_success_populatesEverything() async {
        let service = MockFacilityAdminService()
        let candidate = Fixtures.residencyCandidate()
        let series = Fixtures.recurringSeries()
        service.dashboardResult = .success(Fixtures.facilityDashboard(fillRate7d: 0.8125))
        service.earningsResult = .success(Fixtures.facilityEarnings(grossCents: 120_000))
        service.utilizationResult = .success([
            Fixtures.utilizationBucket(slotCount: 4, claimedCount: 4),
            Fixtures.utilizationBucket(slotCount: 4, claimedCount: 0, unsoldCents: 72_000),
        ])
        service.residencyCandidatesResult = .success([candidate])
        service.recurringSeriesResult = .success([series])
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.dashboard?.fillRatePercent == 81)
        #expect(vm.earnings?.grossCents == 120_000)
        #expect(vm.utilization.totalSlots == 8)
        #expect(vm.utilization.claimedSlots == 4)
        #expect(vm.utilization.claimRatePercent == 50)
        #expect(vm.residencyCandidates == [candidate])
        #expect(vm.recurringSeries == [series])
        #expect(service.dashboardCallCount == 1)
        #expect(service.lastUtilizationWeeks == 4)
    }

    // MARK: Primary failure

    @Test func load_dashboardFailure_setsError() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .failure(TestError.notStubbed)
        service.earningsResult = .success(Fixtures.facilityEarnings())
        let vm = makeVM(service)

        await vm.load()

        if case .error = vm.state {} else { Issue.record("Expected .error, got \(vm.state)") }
        #expect(vm.dashboard == nil)
    }

    @Test func load_noDataError_surfacesFriendlyCopy() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .failure(FacilityAdminError.noData)
        let vm = makeVM(service)

        await vm.load()

        guard case .error(let message) = vm.state else {
            Issue.record("Expected .error, got \(vm.state)"); return
        }
        #expect(message == FacilityAdminError.noData.errorDescription)
    }

    // MARK: Secondary failure → still loaded (graceful degradation)

    @Test func load_earningsFailure_stillLoadedWithNilEarnings() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.earningsResult = .failure(TestError.notStubbed)
        service.utilizationResult = .success([Fixtures.utilizationBucket()])
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)          // secondary failure doesn't fail the screen
        #expect(vm.earnings == nil)
        #expect(vm.dashboard != nil)
    }

    @Test func load_utilizationFailure_stillLoadedWithEmptySummary() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.earningsResult = .success(Fixtures.facilityEarnings())
        service.utilizationResult = .failure(TestError.notStubbed)
        let vm = makeVM(service)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.utilization.hasData == false)
        #expect(vm.utilization.totalSlots == 0)
    }

    // MARK: Period switching

    @Test func selectPeriod_reloadsEarningsForNewWindow() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.earningsResult = .success(Fixtures.facilityEarnings())
        let vm = makeVM(service)
        await vm.load()   // default period is .month → 1 earnings call

        await vm.selectPeriod(.week)

        #expect(vm.period == .week)
        #expect(service.requestedPeriods == [.month, .week])
        #expect(vm.actionError == nil)
    }

    @Test func selectPeriod_samePeriod_isNoOp() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.earningsResult = .success(Fixtures.facilityEarnings())
        let vm = makeVM(service)
        await vm.load()

        await vm.selectPeriod(.month)   // already .month

        #expect(service.earningsCallCount == 1)   // no extra call
    }

    @Test func selectPeriod_failure_setsActionErrorKeepsOldEarnings() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.earningsResult = .success(Fixtures.facilityEarnings(grossCents: 99_999))
        let vm = makeVM(service)
        await vm.load()

        service.earningsResult = .failure(TestError.notStubbed)
        await vm.selectPeriod(.quarter)

        #expect(vm.actionError != nil)
        #expect(vm.earnings?.grossCents == 99_999)   // prior earnings preserved
    }

    // MARK: Custom utilization window flows through

    @Test func load_usesConfiguredWeeks() async {
        let service = MockFacilityAdminService()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        let vm = makeVM(service, weeks: 8)

        await vm.load()

        #expect(service.lastUtilizationWeeks == 8)
    }

    // MARK: Weekly games

    @Test func approve_revalidatesOnServerAndRefreshesRecurringData() async {
        let service = MockFacilityAdminService()
        let sourceMatchId = UUID()
        let candidate = Fixtures.residencyCandidate(sourceMatchId: sourceMatchId)
        let series = Fixtures.recurringSeries()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.residencyCandidatesResult = .success([candidate])
        let vm = makeVM(service)
        await vm.load()

        // The server response after approval: candidate consumed, series active.
        service.residencyCandidatesResult = .success([])
        service.recurringSeriesResult = .success([series])
        await vm.approve(candidate)

        #expect(service.approvalCalls.count == 1)
        #expect(service.approvalCalls.first?.sourceMatchId == sourceMatchId)
        #expect(vm.residencyCandidates.isEmpty)
        #expect(vm.recurringSeries == [series])
        #expect(vm.residencyActionId == nil)
        #expect(vm.actionError == nil)
    }

    @Test func end_stopsSeriesAndRefreshesWithoutCancellingGames() async {
        let service = MockFacilityAdminService()
        let series = Fixtures.recurringSeries()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.recurringSeriesResult = .success([series])
        let vm = makeVM(service)
        await vm.load()

        service.recurringSeriesResult = .success([])
        await vm.end(series)

        #expect(service.endedResidencyIds == [series.id])
        #expect(vm.recurringSeries.isEmpty)
        #expect(vm.residencyActionId == nil)
    }

    @Test func approve_failureKeepsCandidateAndShowsBusinessSafeError() async {
        let service = MockFacilityAdminService()
        let candidate = Fixtures.residencyCandidate()
        service.dashboardResult = .success(Fixtures.facilityDashboard())
        service.residencyCandidatesResult = .success([candidate])
        service.residencyMutationError = TestError.notStubbed
        let vm = makeVM(service)
        await vm.load()

        await vm.approve(candidate)

        #expect(vm.residencyCandidates == [candidate])
        #expect(vm.actionError != nil)
        #expect(vm.residencyActionId == nil)
    }
}

// MARK: - FacilityUtilizationSummary derivation

struct FacilityUtilizationSummaryTests {

    @Test func summary_aggregatesAndRanksDeadHours() {
        let field = UUID()
        let buckets = [
            Fixtures.utilizationBucket(fieldId: field, dow: 2, hourStart: 12,
                                       slotCount: 3, claimedCount: 3, unsoldCents: 0),
            Fixtures.utilizationBucket(fieldId: field, dow: 3, hourStart: 9,
                                       slotCount: 2, claimedCount: 0, unsoldCents: 30_000),
            Fixtures.utilizationBucket(fieldId: field, dow: 4, hourStart: 22,
                                       slotCount: 2, claimedCount: 0, unsoldCents: 90_000),
        ]
        let summary = FacilityUtilizationSummary(buckets: buckets)

        #expect(summary.totalSlots == 7)
        #expect(summary.claimedSlots == 3)
        #expect(summary.claimRatePercent == 43)        // 3/7 → 42.8 → 43
        #expect(summary.unsoldCents == 120_000)
        // Two dead hours, richest-unsold first.
        #expect(summary.topDeadHours.count == 2)
        #expect(summary.topDeadHours.first?.unsoldCents == 90_000)
    }

    @Test func summary_empty_hasNoData() {
        let summary = FacilityUtilizationSummary(buckets: [])
        #expect(summary.hasData == false)
        #expect(summary.claimRate == 0)
        #expect(summary.topDeadHours.isEmpty)
    }

    @Test func summary_deadHourLimit_isRespected() {
        let deadHours = (0..<9).map { i in
            Fixtures.utilizationBucket(dow: 1, hourStart: i,
                                       slotCount: 1, claimedCount: 0, unsoldCents: (i + 1) * 1_000)
        }
        let summary = FacilityUtilizationSummary(buckets: deadHours, deadHourLimit: 5)
        #expect(summary.topDeadHours.count == 5)
        #expect(summary.topDeadHours.first?.unsoldCents == 9_000)   // highest first
    }
}
