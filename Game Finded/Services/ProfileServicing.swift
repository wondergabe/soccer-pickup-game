//
//  ProfileServicing.swift
//  Game Finded
//
//  Contract for profile reads/writes, avatar upload, roster lookups, and host
//  applications. ViewModels depend on this protocol (not the concrete service),
//  so they can be tested against mocks.
//

import Foundation

protocol ProfileServicing {
    /// The signed-in user's full profile.
    func fetchMyProfile() async throws -> Profile
    /// Whether the signed-in user is an approved host.
    func fetchIsHost() async throws -> Bool
    /// Updates the signed-in user's name and preferred position.
    func updateProfile(displayName: String, preferredPosition: String?) async throws
    /// Uploads avatar JPEG data, persists the URL, and returns it.
    func uploadAvatar(_ data: Data) async throws -> String
    /// Name + avatar for a set of user ids (rosters, host cards).
    func fetchPlayers(ids: [UUID]) async throws -> [UUID: PlayerProfile]
    /// A single user's profile by id.
    func fetchProfile(id: UUID) async throws -> Profile
    /// Rates a host 1–5 for a game.
    func rateHost(matchId: UUID, hostId: UUID, stars: Int) async throws
    /// Match ids the current user has already rated the host for.
    func fetchRatedMatchIds() async throws -> Set<UUID>
    /// The current user's most recent host application, if any.
    func fetchMyHostApplication() async throws -> HostApplication?
    /// Submits a host application with the given pitch.
    func applyToHost(message: String) async throws
}
