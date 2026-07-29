//
//  HealthSessionServicing.swift
//  Game Finded
//
//  Testable contract for reading a finished Soccer workout from Apple Health and
//  a transient link store that associates a workout UUID with a kickr match while
//  the current stats screen is alive.
//

import Foundation

@MainActor
protocol HealthSessionServicing {
    var isAvailable: Bool { get }
    var authorizationRequested: Bool { get }

    func restoreAuthorizationState() async
    func requestAuthorization() async throws
    func soccerWorkouts(from start: Date, to end: Date) async throws -> [HealthWorkoutCandidate]
    func metrics(for workout: HealthWorkoutCandidate) async throws -> HealthSessionMetrics
}

extension HealthSessionServicing {
    /// Test doubles and alternate readers can opt out of the production-only
    /// HealthKit migration check.
    func restoreAuthorizationState() async {}
}

protocol HealthWorkoutLinkStoring {
    func workoutID(for matchID: UUID) -> UUID?
    func setWorkoutID(_ workoutID: UUID, for matchID: UUID)
}

final class HealthWorkoutLinkStore: HealthWorkoutLinkStoring {
    private var links: [UUID: UUID] = [:]

    func workoutID(for matchID: UUID) -> UUID? {
        links[matchID]
    }

    func setWorkoutID(_ workoutID: UUID, for matchID: UUID) {
        links[matchID] = workoutID
    }
}
