//
//  StatsService.swift
//  Game Finded
//
//  Reads and writes a player's per-game soccer stats in Supabase.
//

import Foundation
import Supabase

struct StatsService: StatsServicing {
    private let client = SupabaseManager.shared.client

    /// All of the current user's logged stat lines, newest first, with game info.
    func fetchMyStats() async throws -> [GameStat] {
        let userId = try await client.auth.session.user.id
        return try await client
            .from("game_stats")
            .select("*, match:matches(*, slot:slots(*, facility:facilities(*)), reservations(player_id, status, created_at, position, note))")
            .eq("player_id", value: userId)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Match ids the current user has already logged stats for.
    func fetchLoggedMatchIds() async throws -> Set<UUID> {
        let userId = try await client.auth.session.user.id
        struct Row: Decodable { let match_id: UUID }
        let rows: [Row] = try await client
            .from("game_stats")
            .select("match_id")
            .eq("player_id", value: userId)
            .execute()
            .value
        return Set(rows.map(\.match_id))
    }

    /// The current user's existing stat line for a game, if any.
    func fetchStat(matchId: UUID) async throws -> GameStat? {
        let userId = try await client.auth.session.user.id
        let rows: [GameStat] = try await client
            .from("game_stats")
            .select("*")
            .eq("player_id", value: userId)
            .eq("match_id", value: matchId)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Creates or updates the current user's stat line for a game.
    func save(
        matchId: UUID,
        goals: Int,
        assists: Int,
        result: String?,
        selfRating: Int?,
        cleanSheet: Bool
    ) async throws {
        let userId = try await client.auth.session.user.id
        let payload = StatPayload(
            match_id: matchId,
            player_id: userId,
            goals: goals,
            assists: assists,
            result: result,
            self_rating: selfRating,
            clean_sheet: cleanSheet
        )
        try await client
            .from("game_stats")
            .upsert(payload, onConflict: "match_id,player_id")
            .execute()
    }

    private struct StatPayload: Encodable {
        let match_id: UUID
        let player_id: UUID
        let goals: Int
        let assists: Int
        let result: String?
        let self_rating: Int?
        let clean_sheet: Bool
    }
}
