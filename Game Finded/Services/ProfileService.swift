//
//  ProfileService.swift
//  Game Finded
//
//  Reads and writes profile data: the current user's profile, other players'
//  name/avatar for rosters, avatar uploads to Storage, and host ratings.
//

import Foundation
import Supabase

struct ProfileService: ProfileServicing {
    private let client = SupabaseManager.shared.client

    // MARK: - Current user

    func fetchMyProfile() async throws -> Profile {
        let userId = try await client.auth.session.user.id
        return try await client
            .from("profiles")
            .select()
            .eq("id", value: userId)
            .single()
            .execute()
            .value
    }

    /// Whether the signed-in user is an approved host (used to gate hosting UI).
    func fetchIsHost() async throws -> Bool {
        (try? await fetchMyProfile().isHost) ?? false
    }

    func updateProfile(displayName: String, preferredPosition: String?) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("profiles")
            .update(ProfileUpdate(display_name: displayName, preferred_position: preferredPosition))
            .eq("id", value: userId)
            .execute()
    }

    /// Persists the saved matchmaking preferences into the `prefs` jsonb column.
    func updatePrefs(_ prefs: PlayerPrefs) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("profiles")
            .update(PrefsUpdate(prefs: prefs))
            .eq("id", value: userId)
            .execute()
    }

    /// Flips the profile's onboarding flag once the first-run flow finishes.
    func setOnboardingCompleted() async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("profiles")
            .update(["onboarding_completed": true])
            .eq("id", value: userId)
            .execute()
    }

    // MARK: - Favorite facilities

    /// The facility ids the current user has favorited.
    func favoriteFacilityIds() async throws -> Set<UUID> {
        let userId = try await client.auth.session.user.id
        struct Row: Decodable { let facility_id: UUID }
        let rows: [Row] = try await client
            .from("favorite_facilities")
            .select("facility_id")
            .eq("user_id", value: userId)
            .execute()
            .value
        return Set(rows.map(\.facility_id))
    }

    /// Adds a favorite. Upsert on the composite key keeps it idempotent.
    func addFavorite(facilityId: UUID) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("favorite_facilities")
            .upsert(
                FavoritePayload(user_id: userId, facility_id: facilityId),
                onConflict: "user_id,facility_id"
            )
            .execute()
    }

    func removeFavorite(facilityId: UUID) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("favorite_facilities")
            .delete()
            .eq("user_id", value: userId)
            .eq("facility_id", value: facilityId)
            .execute()
    }

    // MARK: - Avatar (Supabase Storage)

    /// Uploads JPEG avatar data, saves the public URL on the profile, returns it.
    ///
    /// The picked photo is downsampled and re-encoded before it leaves the device:
    /// PhotosPicker hands back the untouched camera original, which is multi-megabyte,
    /// often HEIC despite the `image/jpeg` content type below, and usually rotated via
    /// an EXIF flag. See `AvatarImage`.
    func uploadAvatar(_ data: Data) async throws -> String {
        let userId = try await client.auth.session.user.id
        guard let jpeg = AvatarImage.prepare(data) else { throw AvatarImageError.unreadable }
        let path = "\(userId.uuidString).jpg"
        try await client.storage
            .from("avatars")
            .upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))

        // Cache-bust so the freshly uploaded image displays immediately.
        let base = try client.storage.from("avatars").getPublicURL(path: path).absoluteString
        let url = base + "?t=\(Int(Date().timeIntervalSince1970))"

        try await client
            .from("profiles")
            .update(["avatar_url": url])
            .eq("id", value: userId)
            .execute()
        return url
    }

    // MARK: - Other players

    /// Name + avatar for a set of user ids, for rosters/host cards.
    func fetchPlayers(ids: [UUID]) async throws -> [UUID: PlayerProfile] {
        guard !ids.isEmpty else { return [:] }
        let rows: [PlayerProfile] = try await client
            .from("profiles")
            .select("id, display_name, avatar_url, skill_level, games_played, host_rating, host_rating_count, hosted_games_count")
            .in("id", values: ids.map(\.uuidString))
            .execute()
            .value
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
    }

    // MARK: - Host applications (player side)

    /// The current user's most recent host application, if any.
    func fetchMyHostApplication() async throws -> HostApplication? {
        let userId = try await client.auth.session.user.id
        let rows: [HostApplication] = try await client
            .from("host_applications")
            .select()
            .eq("user_id", value: userId)
            .order("created_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func applyToHost(_ draft: HostApplicationDraft) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("host_applications")
            .insert(NewApplication(
                user_id: userId,
                message: draft.trimmedPitch,
                phone: draft.trimmedPhone,
                city: draft.trimmedCity.isEmpty ? nil : draft.trimmedCity,
                postal_code: draft.trimmedPostalCode.isEmpty ? nil : draft.trimmedPostalCode,
                intended_frequency: draft.frequency?.rawValue,
                is_adult: draft.isAdult,
                agreed_conduct: draft.agreedConduct,
                agreed_liability: draft.agreedLiability
            ))
            .execute()
    }

    private struct NewApplication: Encodable {
        let user_id: UUID
        let message: String?
        let phone: String?
        let city: String?
        let postal_code: String?
        let intended_frequency: String?
        let is_adult: Bool
        let agreed_conduct: Bool
        let agreed_liability: Bool
    }

    func fetchProfile(id: UUID) async throws -> Profile {
        try await client
            .from("profiles")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value
    }

    // MARK: - Host ratings

    /// Match ids the current user has already rated the host for.
    func fetchRatedMatchIds() async throws -> Set<UUID> {
        let userId = try await client.auth.session.user.id
        struct Row: Decodable { let match_id: UUID }
        let rows: [Row] = try await client
            .from("host_ratings")
            .select("match_id")
            .eq("rater_id", value: userId)
            .execute()
            .value
        return Set(rows.map(\.match_id))
    }

    func rateHost(matchId: UUID, hostId: UUID, stars: Int) async throws {
        let raterId = try await client.auth.session.user.id
        try await client
            .from("host_ratings")
            .upsert(
                HostRatingPayload(match_id: matchId, host_id: hostId, rater_id: raterId, stars: stars),
                onConflict: "match_id,rater_id"
            )
            .execute()
    }

    // MARK: - Payloads

    private struct ProfileUpdate: Encodable {
        let display_name: String
        let preferred_position: String?
    }

    private struct PrefsUpdate: Encodable {
        let prefs: PlayerPrefs
    }

    private struct FavoritePayload: Encodable {
        let user_id: UUID
        let facility_id: UUID
    }

    private struct HostRatingPayload: Encodable {
        let match_id: UUID
        let host_id: UUID
        let rater_id: UUID
        let stars: Int
    }
}
