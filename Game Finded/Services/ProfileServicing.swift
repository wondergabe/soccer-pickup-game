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
    /// Updates the signed-in user's name, preferred position, and chosen avatar.
    /// `avatarPreset` is a `PresetAvatar` slug, or nil to fall back to initials.
    func updateProfile(displayName: String, preferredPosition: PlayerPosition?, avatarPreset: String?) async throws
    /// Persists the signed-in user's saved matchmaking preferences.
    func updatePrefs(_ prefs: PlayerPrefs) async throws
    /// Marks the signed-in user's first-run onboarding as complete.
    func setOnboardingCompleted() async throws
    /// The facility ids the signed-in user has favorited.
    func favoriteFacilityIds() async throws -> Set<UUID>
    /// Adds a facility to the signed-in user's favorites (idempotent).
    func addFavorite(facilityId: UUID) async throws
    /// Removes a facility from the signed-in user's favorites.
    func removeFavorite(facilityId: UUID) async throws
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
    /// Submits a host application from a completed draft (pitch, contact, location,
    /// intended frequency, and the required eligibility + legal agreements).
    func applyToHost(_ draft: HostApplicationDraft) async throws
}
