//
//  Mocks.swift
//  Game FindedTests
//
//  Recording mocks for the service protocols + small model factories, so tests
//  assert behavior (call counts / args) without touching the network.
//

import Foundation
@testable import Game_Finded

enum TestError: Error { case notStubbed }

// MARK: - Model factories

enum Fixtures {
    static func profile(
        id: UUID = UUID(),
        displayName: String? = "Gabe",
        preferredPosition: String? = "cm",
        isHost: Bool = false,
        hostRating: Double? = nil,
        hostRatingCount: Int = 0,
        isAdmin: Bool? = false
    ) -> Profile {
        Profile(id: id, displayName: displayName, preferredPosition: preferredPosition,
                avatarURL: nil, skillLevel: nil, isHost: isHost,
                hostRating: hostRating, hostRatingCount: hostRatingCount, isAdmin: isAdmin)
    }

    static func application(status: String) -> HostApplication {
        HostApplication(id: UUID(), userId: UUID(), message: "Let me host", status: status, createdAt: Date())
    }

    static func facility(name: String = "Castle Rock Indoor") -> Facility {
        Facility(id: UUID(), name: name, address: nil, city: "Castle Rock",
                 latitude: nil, longitude: nil, contactPhone: nil, photoURL: nil)
    }
}

// MARK: - MockProfileService

@MainActor
final class MockProfileService: ProfileServicing {
    var myProfileResult: Result<Profile, Error> = .failure(TestError.notStubbed)
    var hostApplicationResult: Result<HostApplication?, Error> = .success(nil)

    private(set) var fetchMyProfileCallCount = 0
    private(set) var fetchMyHostApplicationCallCount = 0
    private(set) var applyToHostMessages: [String] = []

    func fetchMyProfile() async throws -> Profile {
        fetchMyProfileCallCount += 1
        return try myProfileResult.get()
    }
    func fetchMyHostApplication() async throws -> HostApplication? {
        fetchMyHostApplicationCallCount += 1
        return try hostApplicationResult.get()
    }
    func applyToHost(message: String) async throws { applyToHostMessages.append(message) }

    // Unused-by-these-tests stubs
    func fetchIsHost() async throws -> Bool { (try? myProfileResult.get().isHost) ?? false }
    func updateProfile(displayName: String, preferredPosition: String?) async throws {}
    func uploadAvatar(_ data: Data) async throws -> String { "" }
    func fetchPlayers(ids: [UUID]) async throws -> [UUID: PlayerProfile] { [:] }
    func fetchProfile(id: UUID) async throws -> Profile { try myProfileResult.get() }
    func rateHost(matchId: UUID, hostId: UUID, stars: Int) async throws {}
    func fetchRatedMatchIds() async throws -> Set<UUID> { [] }
}

// MARK: - MockFacilityService

@MainActor
final class MockFacilityService: FacilityServicing {
    var managedResult: Result<[Facility], Error> = .success([])
    private(set) var fetchManagedCallCount = 0

    func fetchManagedFacilities() async throws -> [Facility] {
        fetchManagedCallCount += 1
        return try managedResult.get()
    }

    // Unused-by-these-tests stubs
    func fetchFields(facilityId: UUID) async throws -> [Field] { [] }
    func createField(facilityId: UUID, name: String, size: String, surface: String?, defaultPrice: Double) async throws {}
    func deleteField(id: UUID) async throws {}
    func fetchRules(fieldId: UUID) async throws -> [AvailabilityRule] { [] }
    func createRule(fieldId: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?) async throws {}
    func deleteRule(id: UUID) async throws {}
    func createSlot(facilityId: UUID, fieldId: UUID, size: String, price: Double, start: Date, end: Date) async throws {}
    func generateSlots(daysAhead: Int) async throws -> Int { 0 }
    func fetchUpcomingSlots(facilityId: UUID) async throws -> [Slot] { [] }
}
