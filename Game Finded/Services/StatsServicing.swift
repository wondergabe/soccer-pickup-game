//
//  StatsServicing.swift
//  Game Finded
//
//  Contract for a player's per-game soccer stats.
//

import Foundation

protocol StatsServicing {
    func fetchMyStats() async throws -> [GameStat]
    func fetchLoggedMatchIds() async throws -> Set<UUID>
    func fetchStat(matchId: UUID) async throws -> GameStat?
    func save(matchId: UUID, goals: Int, assists: Int, result: String?, selfRating: Int?, cleanSheet: Bool) async throws
}
