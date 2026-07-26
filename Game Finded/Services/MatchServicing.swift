//
//  MatchServicing.swift
//  Game Finded
//
//  Contract for hosting, joining, and managing games.
//

import Foundation

protocol MatchServicing {
    func fetchOpenMatches() async throws -> [Match]
    func hostMatch(slotId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws
    func join(matchId: UUID, position: String, note: String?) async throws
    func joinWaitlist(matchId: UUID, position: String, note: String?) async throws
    func leave(matchId: UUID) async throws
    func cancelMatch(matchId: UUID) async throws
    func updateMatch(matchId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws
}
