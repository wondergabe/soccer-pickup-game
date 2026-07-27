//
//  SoccerWorkoutMatcherTests.swift
//  Game FindedTests
//
//  Pins the pure time-window matching used to associate an Apple Health Soccer
//  workout with a finished kickr game.
//

import Foundation
import Testing
@testable import Game_Finded

struct SoccerWorkoutMatcherTests {

    private let gameStart = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func exactWorkout_isMatched() {
        let workout = candidate(startOffset: 0, duration: 90 * 60)

        let result = SoccerWorkoutMatcher.match(
            gameStart: gameStart,
            gameEnd: gameStart.addingTimeInterval(90 * 60),
            candidates: [workout]
        )

        #expect(result == .matched(workout))
    }

    @Test func closestWorkout_winsWhenCandidatesAreClearlyDifferent() {
        let exact = candidate(startOffset: 5 * 60, duration: 80 * 60)
        let earlier = candidate(startOffset: -40 * 60, duration: 35 * 60)

        let result = SoccerWorkoutMatcher.match(
            gameStart: gameStart,
            gameEnd: gameStart.addingTimeInterval(90 * 60),
            candidates: [earlier, exact]
        )

        #expect(result == .matched(exact))
    }

    @Test func similarlyStrongWorkouts_requirePlayerSelection() {
        let first = candidate(startOffset: 0, duration: 80 * 60)
        let second = candidate(startOffset: 4 * 60, duration: 82 * 60)

        let result = SoccerWorkoutMatcher.match(
            gameStart: gameStart,
            gameEnd: gameStart.addingTimeInterval(90 * 60),
            candidates: [first, second]
        )

        #expect(result == .ambiguous([first, second]))
    }

    @Test func unrelatedWorkout_isNotMatched() {
        let hoursLater = candidate(startOffset: 5 * 3600, duration: 60 * 60)

        let result = SoccerWorkoutMatcher.match(
            gameStart: gameStart,
            gameEnd: gameStart.addingTimeInterval(90 * 60),
            candidates: [hoursLater]
        )

        #expect(result == .none)
    }

    private func candidate(startOffset: TimeInterval, duration: TimeInterval) -> HealthWorkoutCandidate {
        let start = gameStart.addingTimeInterval(startOffset)
        return HealthWorkoutCandidate(
            id: UUID(),
            startDate: start,
            endDate: start.addingTimeInterval(duration),
            sourceName: "Apple Watch"
        )
    }
}
