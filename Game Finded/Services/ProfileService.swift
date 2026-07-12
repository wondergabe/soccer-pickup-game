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

    /// Display names for a set of user ids, for showing rosters and host names.
    func fetchDisplayNames(ids: [UUID]) async throws -> [UUID: String] {
        guard !ids.isEmpty else { return [:] }
        let rows: [NamedProfile] = try await client
            .from("profiles")
            .select("id, display_name")
            .in("id", values: ids.map { $0.uuidString })
            .execute()
            .value
        return Dictionary(uniqueKeysWithValues: rows.compactMap { row in
            row.displayName.map { (row.id, $0) }
        })
    }

    private struct HostFlag: Decodable {
        let isHost: Bool
        enum CodingKeys: String, CodingKey { case isHost = "is_host" }
    }

    private struct NamedProfile: Decodable {
        let id: UUID
        let displayName: String?
        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
        }
    }
}
