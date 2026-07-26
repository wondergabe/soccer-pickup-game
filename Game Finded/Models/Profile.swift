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
    /// Chosen `PresetAvatar` slug. Wins over `avatarURL`, which now only ever holds a
    /// legacy uploaded photo — players pick from the catalog instead of uploading.
    var avatarPreset: String?
    var skillLevel: String?
    let isHost: Bool
    let hostRating: Double?
    let hostRatingCount: Int
    var isAdmin: Bool?          // optional so a pre-migration profile still decodes
    var bio: String?            // short host bio, surfaced on the game detail page
    var gamesPlayed: Int?       // maintained games-played count (tenure)
    var hostedGamesCount: Int? = nil  // maintained count of ended games this user hosted
    var onboardingCompleted: Bool?   // optional so a pre-migration profile still decodes
    var prefs: PlayerPrefs?          // saved matchmaking preferences (jsonb column)

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case preferredPosition = "preferred_position"
        case avatarURL = "avatar_url"
        case avatarPreset = "avatar_preset"
        case skillLevel = "skill_level"
        case isHost = "is_host"
        case hostRating = "host_rating"
        case hostRatingCount = "host_rating_count"
        case isAdmin = "is_admin"
        case bio
        case gamesPlayed = "games_played"
        case hostedGamesCount = "hosted_games_count"
        case onboardingCompleted = "onboarding_completed"
        case prefs
    }
}

/// The player's saved matchmaking preferences, persisted in the `profiles.prefs`
/// jsonb column. Every field is optional or defaulted so a missing key — or an
/// empty `{}` object — still decodes cleanly into sensible empties.
struct PlayerPrefs: Codable, Hashable {
    var preferredDays: [Int]            // 0 = Sunday … 6 = Saturday
    var preferredTimesOfDay: [String]   // "morning" | "afternoon" | "evening"
    var defaultPosition: String?        // "st" | "cm" | "cb" | "gk"
    var defaultNote: String?

    init(
        preferredDays: [Int] = [],
        preferredTimesOfDay: [String] = [],
        defaultPosition: String? = nil,
        defaultNote: String? = nil
    ) {
        self.preferredDays = preferredDays
        self.preferredTimesOfDay = preferredTimesOfDay
        self.defaultPosition = defaultPosition
        self.defaultNote = defaultNote
    }

    enum CodingKeys: String, CodingKey {
        case preferredDays = "preferred_days"
        case preferredTimesOfDay = "preferred_times_of_day"
        case defaultPosition = "default_position"
        case defaultNote = "default_note"
    }

    // Tolerant decode: any missing key falls back to its empty default, so both a
    // partially-populated object and an empty `{}` jsonb round-trip without error.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        preferredDays = try container.decodeIfPresent([Int].self, forKey: .preferredDays) ?? []
        preferredTimesOfDay = try container.decodeIfPresent([String].self, forKey: .preferredTimesOfDay) ?? []
        defaultPosition = try container.decodeIfPresent(String.self, forKey: .defaultPosition)
        defaultNote = try container.decodeIfPresent(String.self, forKey: .defaultNote)
    }
}

/// Just what we need to render another player on a roster: name, avatar, plus
/// the light social-proof tenure signal shown on the detail page. When this
/// player is a game's host, the trust fields below are populated too so the feed
/// card can show "who's hosting" without a second fetch.
struct PlayerProfile: Codable, Hashable {
    let id: UUID
    let displayName: String?
    let avatarURL: String?
    /// Chosen `PresetAvatar` slug; wins over `avatarURL` (a legacy uploaded photo).
    var avatarPreset: String? = nil
    let skillLevel: String?     // decoded from profiles; not surfaced on the roster
    let gamesPlayed: Int?       // tenure badge ("120 games played" / "New — say hi")
    /// Host trust signals — non-nil only for players who host. Feed cards read these
    /// through `HostReputation` for the pre-tap confidence badge. Reliability +
    /// experience only, never a skill signal.
    var hostRating: Double? = nil
    var hostRatingCount: Int? = nil
    var hostedGamesCount: Int? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarURL = "avatar_url"
        case avatarPreset = "avatar_preset"
        case skillLevel = "skill_level"
        case gamesPlayed = "games_played"
        case hostRating = "host_rating"
        case hostRatingCount = "host_rating_count"
        case hostedGamesCount = "hosted_games_count"
    }
}
