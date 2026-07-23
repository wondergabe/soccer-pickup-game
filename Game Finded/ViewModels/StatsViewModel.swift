//
//  StatsViewModel.swift
//  Game Finded
//
//  Loads the player's logged stats and derives career aggregates for the Stats hub.
//

import Foundation
import Observation

@MainActor
@Observable
final class StatsViewModel {

    enum LoadState {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var stats: [GameStat] = []
    /// Server-maintained tenure count, used for the games-played badge milestones.
    private(set) var gamesPlayed = 0

    private let service: StatsServicing
    private let profileService: ProfileServicing

    init(service: StatsServicing = StatsService(),
         profileService: ProfileServicing = ProfileService()) {
        self.service = service
        self.profileService = profileService
    }

    // MARK: - Aggregates

    var gamesLogged: Int { stats.count }
    var totalGoals: Int { stats.reduce(0) { $0 + $1.goals } }
    var totalAssists: Int { stats.reduce(0) { $0 + $1.assists } }

    // MARK: - This week

    private var weekStart: Date {
        Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    }
    private var weekStats: [GameStat] {
        stats.filter { ($0.match?.slot?.startTime ?? .distantPast) >= weekStart }
    }
    var weekGoals: Int { weekStats.reduce(0) { $0 + $1.goals } }
    var weekAssists: Int { weekStats.reduce(0) { $0 + $1.assists } }
    var weekGames: Int { weekStats.count }
    var weekWins: Int { weekStats.filter { $0.result == "win" }.count }
    var weekDraws: Int { weekStats.filter { $0.result == "draw" }.count }
    var weekLosses: Int { weekStats.filter { $0.result == "loss" }.count }
    var wins: Int { stats.filter { $0.result == "win" }.count }
    var draws: Int { stats.filter { $0.result == "draw" }.count }
    var losses: Int { stats.filter { $0.result == "loss" }.count }

    var decidedGames: Int { wins + draws + losses }
    var winRate: Int {
        guard decidedGames > 0 else { return 0 }
        return Int((Double(wins) / Double(decidedGames) * 100).rounded())
    }

    var ratedGames: [Int] { stats.compactMap(\.selfRating) }
    var averageRating: Double? {
        guard !ratedGames.isEmpty else { return nil }
        return Double(ratedGames.reduce(0, +)) / Double(ratedGames.count)
    }

    // MARK: - Streak & badges (private to the player)

    /// Consecutive weeks with ≥1 game — the streak flame.
    var streak: Int { PlayerStreaks.weeklyStreak(stats: stats) }
    /// Earned "show up" badges, showing-up-first with fun extras last.
    var badges: [PlayerStreaks.Badge] { PlayerStreaks.badges(stats: stats, gamesPlayed: gamesPlayed) }

    func load() async {
        do {
            stats = try await service.fetchMyStats()
            // Tenure count powers the games-played badges; fall back to the log count.
            gamesPlayed = (try? await profileService.fetchMyProfile())?.gamesPlayed ?? stats.count
            state = .loaded
        } catch {
            state = .error(error.localizedDescription)
        }
    }
}
