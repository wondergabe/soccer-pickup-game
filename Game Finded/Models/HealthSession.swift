//
//  HealthSession.swift
//  Game Finded
//
//  Device-only representations of a Soccer workout candidate and its derived
//  Apple Health metrics. These values are never encoded or sent to Supabase.
//

import Foundation

struct HealthWorkoutCandidate: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let sourceName: String

    var duration: TimeInterval {
        max(0, endDate.timeIntervalSince(startDate))
    }
}

struct HealthSessionMetrics: Equatable, Sendable {
    let workoutID: UUID
    let sourceName: String
    let startDate: Date
    let endDate: Date
    let duration: TimeInterval
    let steps: Int?
    let distanceMeters: Double?
    let activeCalories: Double?
    let averageHeartRate: Double?
    let maximumHeartRate: Double?

    var distanceMiles: Double? {
        distanceMeters.map { $0 / 1_609.344 }
    }
}

enum SoccerWorkoutMatchResult: Equatable {
    case none
    case matched(HealthWorkoutCandidate)
    case ambiguous([HealthWorkoutCandidate])
}

/// Pure, deterministic association logic. HealthKit filtering ensures every
/// candidate is already a Soccer workout; this type decides only which one best
/// overlaps the scheduled kickr game.
enum SoccerWorkoutMatcher {
    private struct Scored {
        let candidate: HealthWorkoutCandidate
        let score: Double
    }

    static func match(
        gameStart: Date,
        gameEnd: Date,
        candidates: [HealthWorkoutCandidate]
    ) -> SoccerWorkoutMatchResult {
        guard gameEnd > gameStart else { return .none }

        let scored = candidates.compactMap {
            score($0, gameStart: gameStart, gameEnd: gameEnd)
        }
        .sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.candidate.startDate < $1.candidate.startDate
        }

        guard let best = scored.first, best.score >= 0.45 else { return .none }

        if scored.count > 1 {
            let second = scored[1]
            if second.score >= 0.45, best.score - second.score <= 0.08 {
                let choices = [best.candidate, second.candidate]
                    .sorted { $0.startDate < $1.startDate }
                return .ambiguous(choices)
            }
        }

        return .matched(best.candidate)
    }

    private static func score(
        _ candidate: HealthWorkoutCandidate,
        gameStart: Date,
        gameEnd: Date
    ) -> Scored? {
        let gameDuration = gameEnd.timeIntervalSince(gameStart)
        let workoutDuration = candidate.duration
        guard workoutDuration >= 15 * 60, workoutDuration <= 4 * 3600 else { return nil }

        let overlapStart = max(gameStart, candidate.startDate)
        let overlapEnd = min(gameEnd, candidate.endDate)
        let overlap = overlapEnd.timeIntervalSince(overlapStart)
        guard overlap >= 15 * 60 else { return nil }

        let startDifference = abs(candidate.startDate.timeIntervalSince(gameStart))
        guard startDifference <= 60 * 60 else { return nil }

        let gameCoverage = min(1, overlap / gameDuration)
        let workoutCoverage = min(1, overlap / workoutDuration)
        let startProximity = max(0, 1 - startDifference / (60 * 60))
        let score = gameCoverage * 0.55 + workoutCoverage * 0.30 + startProximity * 0.15
        return Scored(candidate: candidate, score: score)
    }
}
