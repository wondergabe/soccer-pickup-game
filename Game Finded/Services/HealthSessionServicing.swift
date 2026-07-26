//
//  HealthSessionServicing.swift
//  Game Finded
//
//  Testable contract for reading a finished Soccer workout from Apple Health and
//  a tiny on-device link store that associates a workout UUID with a kickr match.
//

import Foundation

@MainActor
protocol HealthSessionServicing {
    var isAvailable: Bool { get }
    var authorizationRequested: Bool { get }

    func requestAuthorization() async throws
    func soccerWorkouts(from start: Date, to end: Date) async throws -> [HealthWorkoutCandidate]
    func metrics(for workout: HealthWorkoutCandidate) async throws -> HealthSessionMetrics
}

protocol HealthWorkoutLinkStoring {
    func workoutID(for matchID: UUID) -> UUID?
    func setWorkoutID(_ workoutID: UUID, for matchID: UUID)
}

struct HealthWorkoutLinkStore: HealthWorkoutLinkStoring {
    private let defaults: UserDefaults
    private let keyPrefix = "healthWorkoutLink."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func workoutID(for matchID: UUID) -> UUID? {
        defaults.string(forKey: keyPrefix + matchID.uuidString).flatMap(UUID.init(uuidString:))
    }

    func setWorkoutID(_ workoutID: UUID, for matchID: UUID) {
        defaults.set(workoutID.uuidString, forKey: keyPrefix + matchID.uuidString)
    }
}
