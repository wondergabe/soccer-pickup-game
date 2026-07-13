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

    static func field(facilityId: UUID = UUID()) -> Field {
        Field(id: UUID(), facilityId: facilityId, name: "Pod 1", size: "6v6", surface: nil, defaultPrice: 180)
    }

    static func rule(fieldId: UUID = UUID(), active: Bool = true) -> AvailabilityRule {
        AvailabilityRule(id: UUID(), fieldId: fieldId, weekday: 2, startMinute: 1080, endMinute: 1260,
                         slotMinutes: 90, price: nil, active: active)
    }

    static func slot(status: String = "open") -> Slot {
        Slot(id: UUID(), facilityId: UUID(), startTime: Date().addingTimeInterval(3600),
             endTime: Date().addingTimeInterval(9000), fieldSize: "6v6", basePrice: 180, status: status, facility: nil)
    }

    static func blackout(fieldId: UUID = UUID()) -> FieldBlackout {
        FieldBlackout(id: UUID(), fieldId: fieldId, startsAt: Date(), endsAt: Date().addingTimeInterval(3600), reason: "Holiday")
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
    var fieldsResult: Result<[Field], Error> = .success([])
    var rulesResult: Result<[AvailabilityRule], Error> = .success([])
    var blackoutsResult: Result<[FieldBlackout], Error> = .success([])
    var fieldSlotsResult: Result<[Slot], Error> = .success([])
    var upcomingResult: Result<[Slot], Error> = .success([])
    var generateResult: Result<Int, Error> = .success(0)
    /// When set, every mutating call throws it (for error-path tests).
    var mutationError: Error?

    private(set) var fetchManagedCallCount = 0
    private(set) var createFieldCallCount = 0
    private(set) var generateCallCount = 0
    private(set) var createRuleCallCount = 0
    private(set) var updateRuleCallCount = 0
    private(set) var deleteRuleCallCount = 0
    private(set) var createBlackoutCallCount = 0
    private(set) var deleteBlackoutCallCount = 0
    private(set) var createSlotCallCount = 0

    func fetchManagedFacilities() async throws -> [Facility] {
        fetchManagedCallCount += 1
        return try managedResult.get()
    }
    func fetchFields(facilityId: UUID) async throws -> [Field] { try fieldsResult.get() }
    func createField(facilityId: UUID, name: String, size: String, surface: String?, defaultPrice: Double) async throws {
        if let mutationError { throw mutationError }; createFieldCallCount += 1
    }
    func deleteField(id: UUID) async throws { if let mutationError { throw mutationError } }
    func fetchRules(fieldId: UUID) async throws -> [AvailabilityRule] { try rulesResult.get() }
    func createRule(fieldId: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?) async throws {
        if let mutationError { throw mutationError }; createRuleCallCount += 1
    }
    func updateRule(id: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?, active: Bool) async throws {
        if let mutationError { throw mutationError }; updateRuleCallCount += 1
    }
    func deleteRule(id: UUID) async throws { if let mutationError { throw mutationError }; deleteRuleCallCount += 1 }
    func fetchBlackouts(fieldId: UUID) async throws -> [FieldBlackout] { try blackoutsResult.get() }
    func createBlackout(fieldId: UUID, start: Date, end: Date, reason: String?) async throws {
        if let mutationError { throw mutationError }; createBlackoutCallCount += 1
    }
    func deleteBlackout(id: UUID) async throws { if let mutationError { throw mutationError }; deleteBlackoutCallCount += 1 }
    func createSlot(facilityId: UUID, fieldId: UUID, size: String, price: Double, start: Date, end: Date) async throws {
        if let mutationError { throw mutationError }; createSlotCallCount += 1
    }
    func generateSlots(daysAhead: Int) async throws -> Int { generateCallCount += 1; return try generateResult.get() }
    func fetchUpcomingSlots(facilityId: UUID) async throws -> [Slot] { try upcomingResult.get() }
    func fetchFieldSlots(fieldId: UUID) async throws -> [Slot] { try fieldSlotsResult.get() }
}
