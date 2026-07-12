//
//  Match.swift
//  Game Finded
//
//  A hosted game: one host claims an open slot and sets the match parameters.
//  Other players RSVP via `reservations`. We embed the slot (+ facility) and the
//  roster's player IDs so we can show spots-left and whether the current user is in.
//

import Foundation

/// Minimal roster entry — we only fetch player_id to count spots and detect "am I in".
struct RosterEntry: Codable, Hashable {
    let playerId: UUID

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
    }
}

struct Match: Codable, Identifiable, Hashable {
    let id: UUID
    let slotId: UUID
    let hostId: UUID
    let skillLevel: String     // "all" | "beginner" | "intermediate" | "advanced"
    let genderMix: String      // "coed" | "mens" | "womens"
    let playerCap: Int
    let status: String         // "open" | "full" | "cancelled"
    let slot: Slot?
    let reservations: [RosterEntry]

    enum CodingKeys: String, CodingKey {
        case id
        case slotId = "slot_id"
        case hostId = "host_id"
        case skillLevel = "skill_level"
        case genderMix = "gender_mix"
        case playerCap = "player_cap"
        case status
        case slot
        case reservations
    }

    var joinedCount: Int { reservations.count }
    var spotsLeft: Int { max(0, playerCap - joinedCount) }
    var isFull: Bool { joinedCount >= playerCap }

    func isJoined(by userId: UUID?) -> Bool {
        guard let userId else { return false }
        return reservations.contains { $0.playerId == userId }
    }

    func isHosted(by userId: UUID?) -> Bool {
        guard let userId else { return false }
        return hostId == userId
    }
}
