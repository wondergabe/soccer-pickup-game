//
//  Match.swift
//  Game Finded
//
//  A hosted game: one host claims an open slot and sets the match parameters.
//  Other players RSVP via `reservations`. We embed the slot (+ facility) and the
//  roster (player id + status + created_at) so we can show counts, waitlist
//  position, and whether the current user is in.
//

import Foundation

/// A roster entry as returned by the embedded `reservations(...)` select.
struct RosterEntry: Codable, Hashable {
    let playerId: UUID
    let status: String        // "confirmed" | "waitlist"
    let createdAt: Date?
    let position: String?     // "any" | "goalkeeper" | "outfield"
    let note: String?         // optional note to the host

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case status
        case createdAt = "created_at"
        case position
        case note
    }
}

struct Match: Codable, Identifiable, Hashable {
    let id: UUID
    let slotId: UUID
    let hostId: UUID
    let skillLevel: String     // "all" | "beginner" | "intermediate" | "advanced"
    let genderMix: String      // "coed" | "mens" | "womens"
    let playerCap: Int
    let minPlayers: Int        // 0 = no minimum
    let description: String?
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
        case minPlayers = "min_players"
        case description
        case status
        case slot
        case reservations
    }

    // MARK: - Roster math (confirmed vs waitlist)

    var confirmed: [RosterEntry] { reservations.filter { $0.status == "confirmed" } }
    var joinedCount: Int { confirmed.count }
    var waitlistCount: Int { reservations.filter { $0.status == "waitlist" }.count }
    var spotsLeft: Int { max(0, playerCap - joinedCount) }
    var isFull: Bool { joinedCount >= playerCap }

    /// Whether enough players have confirmed for the game to actually run.
    var meetsMinimum: Bool { minPlayers <= 0 || joinedCount >= minPlayers }
    var playersUntilMinimum: Int { max(0, minPlayers - joinedCount) }

    func myStatus(_ userId: UUID?) -> String? {
        guard let userId else { return nil }
        return reservations.first { $0.playerId == userId }?.status
    }

    func isJoined(by userId: UUID?) -> Bool { myStatus(userId) != nil }
    func isConfirmed(by userId: UUID?) -> Bool { myStatus(userId) == "confirmed" }
    func isWaitlisted(by userId: UUID?) -> Bool { myStatus(userId) == "waitlist" }
    func isHosted(by userId: UUID?) -> Bool { userId != nil && hostId == userId }

    /// 1-based waitlist position for the given user, or nil if not waitlisted.
    func waitlistPosition(of userId: UUID?) -> Int? {
        guard let userId else { return nil }
        let ordered = reservations
            .filter { $0.status == "waitlist" }
            .sorted { ($0.createdAt ?? .distantFuture) < ($1.createdAt ?? .distantFuture) }
        guard let index = ordered.firstIndex(where: { $0.playerId == userId }) else { return nil }
        return index + 1
    }

    // MARK: - Display labels

    var skillLabel: String {
        switch skillLevel {
        case "beginner": "Beginner"
        case "intermediate": "Intermediate"
        case "advanced": "Advanced"
        default: "All levels"
        }
    }

    var genderLabel: String {
        switch genderMix {
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Co-ed"
        }
    }
}
