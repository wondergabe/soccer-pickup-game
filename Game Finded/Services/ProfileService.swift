//
//  ProfileService.swift
//  Game Finded
//
//  Reads the current user's profile. Right now we only need the `is_host` flag,
//  which gates the ability to create (host) games.
//

import Foundation
import Supabase

struct ProfileService {
    private let client = SupabaseManager.shared.client

    /// Whether the signed-in user is an approved host.
    func fetchIsHost() async throws -> Bool {
        let userId = try await client.auth.session.user.id
        let rows: [HostFlag] = try await client
            .from("profiles")
            .select("is_host")
            .eq("id", value: userId)
            .limit(1)
            .execute()
            .value
        return rows.first?.isHost ?? false
    }

    private struct HostFlag: Decodable {
        let isHost: Bool
        enum CodingKeys: String, CodingKey { case isHost = "is_host" }
    }
}
