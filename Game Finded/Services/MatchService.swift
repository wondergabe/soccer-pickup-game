//
//  MatchService.swift
//  Game Finded
//
//  Postgrest calls for hosting games and RSVPing. Hosting goes through a database
//  function (`host_match`) so claiming the slot, creating the match, and adding the
//  host to the roster all happen atomically. Roster status is assigned server-side.
//

import Foundation
import Supabase

struct MatchService: MatchServicing {
    private let client = SupabaseManager.shared.client

    // MARK: - Read

    /// Joinable games (open or full, not cancelled) with slot, facility, and roster.
    func fetchOpenMatches() async throws -> [Match] {
        try await client
            .from("matches")
            .select("*, slot:slots(*, facility:facilities(*)), reservations(player_id, status, created_at, position, note)")
            .in("status", values: ["open", "full"])
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    // MARK: - Write

    /// Claims an open slot and creates a match with the host as player 1.
    func hostMatch(
        slotId: UUID,
        skillLevel: String,
        genderMix: String,
        playerCap: Int,
        minPlayers: Int,
        description: String?
    ) async throws {
        try await client
            .rpc("host_match", params: HostParams(
                p_slot_id: slotId,
                p_skill_level: skillLevel,
                p_gender_mix: genderMix,
                p_player_cap: playerCap,
                p_min_players: minPlayers,
                p_description: description
            ))
            .execute()
    }

    /// RSVP the current user with a position preference and optional note.
    /// The DB assigns confirmed or waitlist automatically.
    func join(matchId: UUID, position: String, note: String?) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("reservations")
            .insert(NewReservation(match_id: matchId, player_id: userId, position: position, note: note))
            .execute()
    }

    /// Host-only: cancel a game. Routes through the `cancel-match` Edge function so
    /// every confirmed payer is refunded 100% via Stripe BEFORE the match is
    /// cancelled and the slot freed (SQL can't call Stripe, so cancellation can't be
    /// a bare RPC anymore).
    func cancelMatch(matchId: UUID) async throws {
        try await client.functions.invoke(
            "cancel-match",
            options: FunctionInvokeOptions(body: CancelRequest(match_id: matchId.uuidString))
        )
    }

    /// Host-only: update a game's settings.
    func updateMatch(
        matchId: UUID,
        skillLevel: String,
        genderMix: String,
        playerCap: Int,
        minPlayers: Int,
        description: String?
    ) async throws {
        try await client
            .from("matches")
            .update(MatchUpdate(
                skill_level: skillLevel,
                gender_mix: genderMix,
                player_cap: playerCap,
                min_players: minPlayers,
                description: description
            ))
            .eq("id", value: matchId)
            .execute()
    }

    /// Cancel the current user's RSVP.
    func leave(matchId: UUID) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("reservations")
            .delete()
            .eq("match_id", value: matchId)
            .eq("player_id", value: userId)
            .execute()
    }

    // MARK: - Encodable payloads

    private struct HostParams: Encodable {
        let p_slot_id: UUID
        let p_skill_level: String
        let p_gender_mix: String
        let p_player_cap: Int
        let p_min_players: Int
        let p_description: String?

        enum CodingKeys: String, CodingKey {
            case p_slot_id, p_skill_level, p_gender_mix, p_player_cap, p_min_players, p_description
        }

        // Always send p_description (as null when empty) so the RPC's argument
        // list matches the 6-arg host_match function even with no details.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(p_slot_id, forKey: .p_slot_id)
            try c.encode(p_skill_level, forKey: .p_skill_level)
            try c.encode(p_gender_mix, forKey: .p_gender_mix)
            try c.encode(p_player_cap, forKey: .p_player_cap)
            try c.encode(p_min_players, forKey: .p_min_players)
            try c.encode(p_description, forKey: .p_description)
        }
    }

    private struct NewReservation: Encodable {
        let match_id: UUID
        let player_id: UUID
        let position: String
        let note: String?
    }

    private struct CancelRequest: Encodable {
        let match_id: String
    }

    private struct MatchUpdate: Encodable {
        let skill_level: String
        let gender_mix: String
        let player_cap: Int
        let min_players: Int
        let description: String?
    }
}
