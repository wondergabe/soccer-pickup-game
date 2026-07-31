//
//  StatsLogViewModel.swift
//  Game Finded
//
//  Loads and saves manual game stats while privately matching the finished match
//  to a Soccer workout from Apple Health.
//

import Foundation
import Observation

@MainActor
@Observable
final class StatsLogViewModel {
    enum HealthState: Equatable {
        case unavailable
        case notConnected
        case loading
        case noWorkout
        case matched(HealthSessionMetrics)
        case ambiguous([HealthWorkoutCandidate])
        case error(String)
    }

    let match: Match

    var goals = 0
    var assists = 0
    var result: String?
    var rating = 0
    var cleanSheet = false
    private(set) var isSaving = false
    private(set) var saveError: String?
    private(set) var healthState: HealthState = .loading

    private let statsService: StatsServicing
    private let healthService: HealthSessionServicing
    private let workoutLinks: HealthWorkoutLinkStoring

    init(
        match: Match,
        statsService: StatsServicing = StatsService(),
        healthService: HealthSessionServicing? = nil,
        workoutLinks: HealthWorkoutLinkStoring = HealthWorkoutLinkStore()
    ) {
        self.match = match
        self.statsService = statsService
        self.healthService = healthService ?? HealthSessionService()
        self.workoutLinks = workoutLinks
    }

    var healthMetrics: HealthSessionMetrics? {
        guard case .matched(let metrics) = healthState else { return nil }
        return metrics
    }

    func load() async {
        if let existing = try? await statsService.fetchStat(matchId: match.id) {
            goals = existing.goals
            assists = existing.assists
            result = existing.result
            rating = existing.selfRating ?? 0
            cleanSheet = existing.cleanSheet
        }

        guard healthService.isAvailable else {
            healthState = .unavailable
            return
        }
        await healthService.restoreAuthorizationState()
        guard healthService.authorizationRequested else {
            healthState = .notConnected
            return
        }
        await refreshHealth()
    }

    func connectHealth() async {
        do {
            try await healthService.requestAuthorization()
            Haptics.success()
            await refreshHealth()
        } catch {
            healthState = .error("Apple Health couldn't be connected. You can still save your game stats.")
            Haptics.warning()
        }
    }

    func refreshHealth() async {
        guard let slot = match.slot else {
            healthState = .error("This game's time is unavailable.")
            return
        }

        healthState = .loading
        do {
            // Wearables can start early or finish syncing late. The matcher remains
            // strict enough to avoid silently attaching an unrelated Soccer workout.
            let candidates = try await healthService.soccerWorkouts(
                from: slot.startTime.addingTimeInterval(-60 * 60),
                to: slot.endTime.addingTimeInterval(2 * 3600)
            )

            if let linkedID = workoutLinks.workoutID(for: match.id),
               let linked = candidates.first(where: { $0.id == linkedID }) {
                await loadMetrics(for: linked)
                return
            }

            switch SoccerWorkoutMatcher.match(
                gameStart: slot.startTime,
                gameEnd: slot.endTime,
                candidates: candidates
            ) {
            case .none:
                healthState = .noWorkout
            case .matched(let workout):
                await loadMetrics(for: workout)
            case .ambiguous(let workouts):
                healthState = .ambiguous(workouts)
            }
        } catch {
            healthState = .error("Apple Health couldn't be checked. Try again in a moment.")
        }
    }

    func selectWorkout(_ workout: HealthWorkoutCandidate) async {
        await loadMetrics(for: workout)
    }

    @discardableResult
    func save() async -> Bool {
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        do {
            // Only manual soccer stats go to Supabase. Apple Health values remain
            // inside HealthKit and are deliberately absent from this service call.
            try await statsService.save(
                matchId: match.id,
                goals: goals,
                assists: assists,
                result: result,
                selfRating: rating == 0 ? nil : rating,
                cleanSheet: cleanSheet
            )
            Haptics.success()
            return true
        } catch {
            saveError = "We couldn't save your stats. Please try again."
            Haptics.warning()
            return false
        }
    }

    func clearSaveError() {
        saveError = nil
    }

    private func loadMetrics(for workout: HealthWorkoutCandidate) async {
        do {
            let metrics = try await healthService.metrics(for: workout)
            workoutLinks.setWorkoutID(workout.id, for: match.id)
            healthState = .matched(metrics)
        } catch {
            healthState = .error("The workout was found, but its metrics aren't available yet. Check again shortly.")
        }
    }
}
