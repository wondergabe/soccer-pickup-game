//
//  StatsLogViewModelTests.swift
//  Game FindedTests
//
//  Verifies the combined manual-stat and private Apple Health post-game flow.
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct StatsLogViewModelTests {

    @Test func load_withoutHealthAuthorization_offersConnection() async {
        let health = MockHealthSessionService()
        health.authorizationRequested = false
        let vm = makeVM(health: health)

        await vm.load()

        #expect(vm.healthState == .notConnected)
        #expect(health.workoutQueryCount == 0)
    }

    @Test func load_matchesSoccerWorkoutAndLoadsMetrics() async {
        let health = MockHealthSessionService()
        health.authorizationRequested = true
        let candidate = healthCandidate()
        let metrics = healthMetrics(workoutID: candidate.id)
        health.candidates = [candidate]
        health.metrics[candidate.id] = metrics
        let vm = makeVM(health: health)

        await vm.load()

        #expect(vm.healthState == .matched(metrics))
        #expect(health.workoutQueryCount == 1)
        #expect(health.metricsQueryCount == 1)
    }

    @Test func checkAgain_retriesAfterWearableSyncDelay() async {
        let health = MockHealthSessionService()
        health.authorizationRequested = true
        let candidate = healthCandidate()
        health.candidates = []
        let vm = makeVM(health: health)
        await vm.load()
        #expect(vm.healthState == .noWorkout)

        let metrics = healthMetrics(workoutID: candidate.id)
        health.candidates = [candidate]
        health.metrics[candidate.id] = metrics
        await vm.refreshHealth()

        #expect(vm.healthState == .matched(metrics))
        #expect(health.workoutQueryCount == 2)
    }

    @Test func selectingAmbiguousWorkout_persistsOnlyLocalAssociation() async {
        let health = MockHealthSessionService()
        health.authorizationRequested = true
        let first = healthCandidate(startOffset: 0)
        let second = healthCandidate(startOffset: 4 * 60)
        health.candidates = [first, second]
        health.metrics[second.id] = healthMetrics(workoutID: second.id)
        let links = MockHealthWorkoutLinkStore()
        let vm = makeVM(health: health, links: links)
        await vm.load()
        #expect(vm.healthState == .ambiguous([first, second]))

        await vm.selectWorkout(second)

        #expect(links.workoutID(for: vm.match.id) == second.id)
        #expect(vm.healthMetrics?.workoutID == second.id)
    }

    private func makeVM(
        health: MockHealthSessionService,
        links: MockHealthWorkoutLinkStore = MockHealthWorkoutLinkStore()
    ) -> StatsLogViewModel {
        StatsLogViewModel(
            match: Fixtures.match(startInHours: -3),
            statsService: MockStatsService(),
            healthService: health,
            workoutLinks: links
        )
    }

    private func healthCandidate(startOffset: TimeInterval = 0) -> HealthWorkoutCandidate {
        let start = Date().addingTimeInterval(-3 * 3600 + startOffset)
        return HealthWorkoutCandidate(
            id: UUID(),
            startDate: start,
            endDate: start.addingTimeInterval(80 * 60),
            sourceName: "Apple Watch"
        )
    }

    private func healthMetrics(workoutID: UUID) -> HealthSessionMetrics {
        HealthSessionMetrics(
            workoutID: workoutID,
            sourceName: "Apple Watch",
            startDate: Date().addingTimeInterval(-3 * 3600),
            endDate: Date().addingTimeInterval(-90 * 60),
            duration: 90 * 60,
            steps: 7_842,
            distanceMeters: 6_437,
            activeCalories: 712,
            averageHeartRate: 154,
            maximumHeartRate: 181
        )
    }
}
