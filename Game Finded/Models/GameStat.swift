//
//  GameStat.swift
//  Game Finded
//
//  A player's logged stat line for a single game (goals, assists, result, etc).
//  One row per (match, player); the match is embedded for the history list.
//

import Foundation

struct GameStat: Codable, Identifiable, Hashable {
    var id: UUID?
    let matchId: UUID
    let playerId: UUID
    let goals: Int
    let assists: Int
    let result: String?       // "win" | "draw" | "loss"
    let selfRating: Int?      // 1...10
    let cleanSheet: Bool
    var match: Match?

    enum CodingKeys: String, CodingKey {
        case id
        case matchId = "match_id"
        case playerId = "player_id"
        case goals
        case assists
        case result
        case selfRating = "self_rating"
        case cleanSheet = "clean_sheet"
        case match
    }

    var resultLabel: String? {
        switch result {
        case "win": "W"
        case "draw": "D"
        case "loss": "L"
        default: nil
        }
    }

    var resultColor: String { result ?? "" } // used by view to pick a color
}
