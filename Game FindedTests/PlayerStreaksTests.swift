//
//  PlayerStreaksTests.swift
//  Game FindedTests
//
//  Unit tests for the pure streak + badge logic: weekly-streak boundaries (current
//  week counts, a gap week resets, one-week grace) and each badge trigger.
//

import Testing
import Foundation
@testable import Game_Finded

struct PlayerStreaksTests {

    // A fixed "now" and a helper to place a game N weeks back (exact 7-day multiples
    // land in distinct consecutive calendar weeks regardless of the week's start day).
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)
    private func weeksAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -7 * n, to: Self.now)!
    }
    private func streak(_ stats: [GameStat]) -> Int {
        PlayerStreaks.weeklyStreak(stats: stats, now: Self.now)
    }

    // MARK: - Weekly streak boundaries

    @Test func streak_emptyIsZero() {
        #expect(streak([]) == 0)
    }

    @Test func streak_currentWeekCounts() {
        #expect(streak([Fixtures.gameStat(start: weeksAgo(0))]) == 1)
    }

    @Test func streak_consecutiveWeeks() {
        let stats = [weeksAgo(0), weeksAgo(1), weeksAgo(2)].map { Fixtures.gameStat(start: $0) }
        #expect(streak(stats) == 3)
    }

    @Test func streak_gapWeekResets() {
        // Played this week and 2–3 weeks ago, but missed last week → the gap resets it.
        let stats = [weeksAgo(0), weeksAgo(2), weeksAgo(3)].map { Fixtures.gameStat(start: $0) }
        #expect(streak(stats) == 1)
    }

    @Test func streak_graceForLastWeekOnly() {
        // Haven't played yet this week, but played last week → still alive (grace).
        let stats = [weeksAgo(1), weeksAgo(2)].map { Fixtures.gameStat(start: $0) }
        #expect(streak(stats) == 2)
    }

    @Test func streak_lapsedAfterAFullMissedWeek() {
        // Newest game is two weeks ago → this week and last week are both empty → 0.
        #expect(streak([Fixtures.gameStat(start: weeksAgo(2))]) == 0)
    }

    // MARK: - Badge triggers

    private func badgeIDs(_ stats: [GameStat], gamesPlayed: Int) -> Set<String> {
        Set(PlayerStreaks.badges(stats: stats, gamesPlayed: gamesPlayed, now: Self.now).map(\.id))
    }

    @Test func badge_firstGame() {
        let ids = badgeIDs([Fixtures.gameStat(start: weeksAgo(0))], gamesPlayed: 1)
        #expect(ids.contains("first-game"))
        #expect(!ids.contains("games-5"))
    }

    @Test func badge_gamesMilestones() {
        #expect(badgeIDs([], gamesPlayed: 5).contains("games-5"))
        #expect(badgeIDs([], gamesPlayed: 10).contains("games-10"))
        #expect(badgeIDs([], gamesPlayed: 25).contains("games-25"))
        // 9 games earns 5 but not 10.
        let nine = badgeIDs([], gamesPlayed: 9)
        #expect(nine.contains("games-5"))
        #expect(!nine.contains("games-10"))
    }

    @Test func badge_threeWeekStreak() {
        let stats = [weeksAgo(0), weeksAgo(1), weeksAgo(2)].map { Fixtures.gameStat(start: $0) }
        #expect(badgeIDs(stats, gamesPlayed: 3).contains("streak-3w"))
        // Only two weeks → no streak badge.
        let two = [weeksAgo(0), weeksAgo(1)].map { Fixtures.gameStat(start: $0) }
        #expect(!badgeIDs(two, gamesPlayed: 2).contains("streak-3w"))
    }

    @Test func badge_triedGoalkeeper() {
        let keeper = [Fixtures.gameStat(start: weeksAgo(0), position: "goalkeeper")]
        #expect(badgeIDs(keeper, gamesPlayed: 1).contains("tried-gk"))
        let outfield = [Fixtures.gameStat(start: weeksAgo(0), position: "cm")]
        #expect(!badgeIDs(outfield, gamesPlayed: 1).contains("tried-gk"))
    }

    @Test func badge_threeDifferentFacilities() {
        let three = (0..<3).map { _ in Fixtures.gameStat(start: weeksAgo(0), facilityId: UUID()) }
        #expect(badgeIDs(three, gamesPlayed: 3).contains("facilities-3"))
        // Two distinct facilities → not yet.
        let fid = UUID()
        let two = [Fixtures.gameStat(facilityId: fid), Fixtures.gameStat(facilityId: fid),
                   Fixtures.gameStat(facilityId: UUID())]
        #expect(!badgeIDs(two, gamesPlayed: 3).contains("facilities-3"))
    }

    @Test func badge_funExtras_hatTrickAndCleanSheet() {
        #expect(badgeIDs([Fixtures.gameStat(goals: 3)], gamesPlayed: 1).contains("hat-trick"))
        #expect(!badgeIDs([Fixtures.gameStat(goals: 2)], gamesPlayed: 1).contains("hat-trick"))
        #expect(badgeIDs([Fixtures.gameStat(cleanSheet: true)], gamesPlayed: 1).contains("clean-sheet"))
    }

    @Test func badge_extrasComeLast() {
        // A hat-trick this week should sort after the showing-up badges.
        let stats = [Fixtures.gameStat(start: weeksAgo(0), goals: 3)]
        let badges = PlayerStreaks.badges(stats: stats, gamesPlayed: 1, now: Self.now)
        let hatTrickIndex = badges.firstIndex { $0.id == "hat-trick" }
        let firstGameIndex = badges.firstIndex { $0.id == "first-game" }
        #expect(hatTrickIndex != nil && firstGameIndex != nil)
        #expect(firstGameIndex! < hatTrickIndex!)
        #expect(badges.first { $0.id == "hat-trick" }?.isExtra == true)
    }
}
