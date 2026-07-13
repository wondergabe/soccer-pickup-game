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

    static func match(id: UUID = UUID(), startInHours: Double = 24, confirmedUser: UUID? = nil) -> Match {
        let start = Date().addingTimeInterval(startInHours * 3600)
        let slot = Slot(id: UUID(), facilityId: UUID(), startTime: start, endTime: start.addingTimeInterval(5400),
                        fieldSize: "6v6", basePrice: 180, status: "open", facility: facility())
        var roster: [RosterEntry] = []
        if let user = confirmedUser {
            roster = [RosterEntry(playerId: user, status: "confirmed", createdAt: Date(), position: "cm", note: nil)]
        }
        return Match(id: id, slotId: slot.id, hostId: UUID(), skillLevel: "all", genderMix: "coed",
                     playerCap: 12, minPlayers: 0, description: nil, status: "open", slot: slot, reservations: roster)
    }
}

// MARK: - MockMatchService

@MainActor
final class MockMatchService: MatchServicing {
    var openMatchesResult: Result<[Match], Error> = .success([])
    var mutationError: Error?

    private(set) var hostCallCount = 0
    private(set) var joinCallCount = 0
    private(set) var leaveCallCount = 0
    private(set) var cancelCallCount = 0
    private(set) var updateCallCount = 0

    func fetchOpenMatches() async throws -> [Match] { try openMatchesResult.get() }
    func hostMatch(slotId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws {
        if let mutationError { throw mutationError }; hostCallCount += 1
    }
    func join(matchId: UUID, position: String, note: String?) async throws {
        if let mutationError { throw mutationError }; joinCallCount += 1
    }
    func leave(matchId: UUID) async throws {
        if let mutationError { throw mutationError }; leaveCallCount += 1
    }
    func cancelMatch(matchId: UUID) async throws {
        if let mutationError { throw mutationError }; cancelCallCount += 1
    }
    func updateMatch(matchId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws {
        if let mutationError { throw mutationError }; updateCallCount += 1
    }
}

// MARK: - MockSlotService

@MainActor
final class MockSlotService: SlotServicing {
    var slotsResult: Result<[Slot], Error> = .success([])
    func fetchOpenSlots() async throws -> [Slot] { try slotsResult.get() }
}

// MARK: - MockStatsService

@MainActor
final class MockStatsService: StatsServicing {
    var loggedResult: Result<Set<UUID>, Error> = .success([])
    func fetchMyStats() async throws -> [GameStat] { [] }
    func fetchLoggedMatchIds() async throws -> Set<UUID> { try loggedResult.get() }
    func fetchStat(matchId: UUID) async throws -> GameStat? { nil }
    func save(matchId: UUID, goals: Int, assists: Int, result: String?, selfRating: Int?, cleanSheet: Bool) async throws {}
}

// MARK: - MockSession

@MainActor
final class MockSession: SessionProviding {
    var userID: UUID? = UUID()
    func currentUserID() async -> UUID? { userID }
}

// MARK: - MockNotificationService

@MainActor
final class MockNotificationService: NotificationScheduling {
    private(set) var scheduled: [(id: String, date: Date)] = []
    private(set) var cancelledIds: [String] = []

    func requestAuthorization() async -> Bool { true }
    func scheduleGameReminder(id: String, title: String, body: String, at date: Date) async {
        scheduled.append((id, date))
    }
    func cancelGameReminder(id: String) { cancelledIds.append(id) }
}

// MARK: - MockCalendarService

@MainActor
final class MockCalendarService: CalendarWriting {
    var addResult = true
    private(set) var addCallCount = 0
    func addEvent(title: String, location: String?, start: Date, end: Date, notes: String?) async -> Bool {
        addCallCount += 1
        return addResult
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
