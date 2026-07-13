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

    // MARK: - Avatar (Supabase Storage)

    /// Uploads JPEG avatar data, saves the public URL on the profile, returns it.
    func uploadAvatar(_ data: Data) async throws -> String {
        let userId = try await client.auth.session.user.id
        let path = "\(userId.uuidString).jpg"
        try await client.storage
            .from("avatars")
            .upload(path, data: data, options: FileOptions(contentType: "image/jpeg", upsert: true))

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
            .select("id, display_name, avatar_url")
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

    func applyToHost(message: String) async throws {
        let userId = try await client.auth.session.user.id
        try await client
            .from("host_applications")
            .insert(NewApplication(user_id: userId, message: message))
            .execute()
    }

    private struct NewApplication: Encodable {
        let user_id: UUID
        let message: String?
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

    private struct HostRatingPayload: Encodable {
        let match_id: UUID
        let host_id: UUID
        let rater_id: UUID
        let stars: Int
    }
}
