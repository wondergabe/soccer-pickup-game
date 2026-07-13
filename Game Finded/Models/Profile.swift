//
//  Profile.swift
//  Game Finded
//
//  The current user's full profile, plus a lightweight version used for showing
//  other players' names/avatars on rosters.
//

import Foundation

struct Profile: Codable, Identifiable, Hashable {
    let id: UUID
    var displayName: String?
    var preferredPosition: String?     // "st" | "cm" | "cb" | "gk"
    var avatarURL: String?
    var skillLevel: String?
    let isHost: Bool
    let hostRating: Double?
    let hostRatingCount: Int
    var isAdmin: Bool?          // optional so a pre-migration profile still decodes

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case preferredPosition = "preferred_position"
        case avatarURL = "avatar_url"
        case skillLevel = "skill_level"
        case isHost = "is_host"
        case hostRating = "host_rating"
        case hostRatingCount = "host_rating_count"
        case isAdmin = "is_admin"
    }
}

/// Just what we need to render another player on a roster.
struct PlayerProfile: Codable, Hashable {
    let id: UUID
    let displayName: String?
    let avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarURL = "avatar_url"
    }
}
