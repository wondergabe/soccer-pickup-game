//
//  PlayerStreaks.swift
//  Game Finded
//
//  Pure, view-agnostic streak + badge logic in the same spirit as MatchGuidance /
//  Tenure. Everything here rewards SHOWING UP, not ability: consecutive weeks
//  played, games-played milestones, trying goalkeeper, playing different spots.
//  Hat-trick / clean sheet are fun extras, never the headline.
//
//  These signals — streaks, badges, and the selfRating stat — are PRIVATE to the
//  player. They power the Stats hub only and are never surfaced on rosters or on
//  profiles other players see.
//

import Foundation

enum PlayerStreaks {

    // MARK: - Weekly streak

    /// Consecutive calendar weeks (each with ≥1 played game) ending at the present.
    /// The current week counts as soon as one game is played in it; a fully missed
    /// week resets the streak to 0. A one-week grace applies: if you haven't played
    /// yet *this* week but played *last* week, the streak is still considered alive
    /// (it only lapses once a whole week passes with no game).
    static func weeklyStreak(stats: [GameStat], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let playedWeeks = Set(stats.compactMap { stat -> Date? in
            guard let start = stat.match?.slot?.startTime else { return nil }
            return weekStart(start, calendar)
        })
        guard !playedWeeks.isEmpty else { return 0 }

        let thisWeek = weekStart(now, calendar)
        guard let lastWeek = calendar.date(byAdding: .day, value: -7, to: thisWeek) else { return 0 }

        // Anchor on this week if played, else last week (grace), else the streak lapsed.
        var cursor: Date
        if playedWeeks.contains(thisWeek) { cursor = thisWeek }
        else if playedWeeks.contains(lastWeek) { cursor = lastWeek }
        else { return 0 }

        var streak = 0
        while playedWeeks.contains(cursor) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -7, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    /// The start of the calendar week containing `date`.
    static func weekStart(_ date: Date, _ calendar: Calendar = .current) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    // MARK: - Badges

    /// A "show up" achievement. `isExtra` marks the fun-but-not-the-point ones.
    struct Badge: Identifiable, Hashable {
        let id: String
        let title: String
        let systemImage: String
        var isExtra: Bool = false
    }

    /// The badges a player has earned, ordered showing-up-first, extras last. Uses
    /// `gamesPlayed` (the server-maintained tenure count) for the count milestones and
    /// the logged `stats` for the behavioral ones.
    static func badges(stats: [GameStat], gamesPlayed: Int,
                       now: Date = Date(), calendar: Calendar = .current) -> [Badge] {
        var earned: [Badge] = []

        // Games-played milestones — be generous if the tenure count lags the log.
        let games = max(gamesPlayed, stats.count)
        if games >= 1  { earned.append(Badge(id: "first-game", title: "First game", systemImage: "figure.soccer")) }
        if games >= 5  { earned.append(Badge(id: "games-5",  title: "5 games",  systemImage: "5.circle.fill")) }
        if games >= 10 { earned.append(Badge(id: "games-10", title: "10 games", systemImage: "10.circle.fill")) }
        if games >= 25 { earned.append(Badge(id: "games-25", title: "25 games", systemImage: "25.circle.fill")) }

        // Consistency.
        if weeklyStreak(stats: stats, now: now, calendar: calendar) >= 3 {
            earned.append(Badge(id: "streak-3w", title: "3 weeks in a row", systemImage: "flame.fill"))
        }

        // Trying things / getting around.
        if stats.contains(where: playedGoalkeeper) {
            earned.append(Badge(id: "tried-gk", title: "Tried goalkeeper", systemImage: "hand.raised.fill"))
        }
        if distinctFacilities(stats).count >= 3 {
            earned.append(Badge(id: "facilities-3", title: "3 different spots", systemImage: "mappin.and.ellipse"))
        }

        // Fun extras — deliberately last.
        if stats.contains(where: { $0.goals >= 3 }) {
            earned.append(Badge(id: "hat-trick", title: "Hat-trick", systemImage: "soccerball", isExtra: true))
        }
        if stats.contains(where: { $0.cleanSheet }) {
            earned.append(Badge(id: "clean-sheet", title: "Clean sheet", systemImage: "lock.shield.fill", isExtra: true))
        }

        return earned
    }

    // MARK: - Helpers

    /// Whether the player kept goal in this game, read from their own roster entry.
    static func playedGoalkeeper(_ stat: GameStat) -> Bool {
        let position = stat.match?.reservation(of: stat.playerId)?.position
        return position == "gk" || position == "goalkeeper"
    }

    /// Distinct facility ids across the logged games.
    static func distinctFacilities(_ stats: [GameStat]) -> Set<UUID> {
        Set(stats.compactMap { $0.match?.slot?.facilityId })
    }
}
