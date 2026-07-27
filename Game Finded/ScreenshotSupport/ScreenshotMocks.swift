//
//  ScreenshotMocks.swift
//  Game Finded
//
//  In-app mock services for the screenshot harness (DEBUG-only). Each conforms to a
//  production `*Servicing` protocol but returns curated `DemoData` and performs no
//  I/O, so the real player screens render fully offline. Mutations are no-ops.
//

#if DEBUG
import Foundation
import CoreLocation

// MARK: - Games / slots

struct DemoMatchService: MatchServicing {
    func fetchOpenMatches() async throws -> [Match] { DemoData.shared.matches }
    func hostMatch(slotId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws {}
    func joinWaitlist(matchId: UUID, position: PlayerPosition, note: String?) async throws {}
    func leave(matchId: UUID) async throws {}
    func cancelMatch(matchId: UUID) async throws {}
    func updateMatch(matchId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws {}
}

struct DemoSlotService: SlotServicing {
    func fetchOpenSlots() async throws -> [Slot] { DemoData.shared.slots }
}

// MARK: - Profiles

struct DemoProfileService: ProfileServicing {
    func fetchMyProfile() async throws -> Profile { DemoData.shared.profile }
    func fetchIsHost() async throws -> Bool { DemoData.shared.profile.isHost }
    func updateProfile(displayName: String, preferredPosition: PlayerPosition?, avatarPreset: String?) async throws {}
    func updatePrefs(_ prefs: PlayerPrefs) async throws {}
    func setOnboardingCompleted() async throws {}
    func favoriteFacilityIds() async throws -> Set<UUID> { DemoData.shared.favorites }
    func addFavorite(facilityId: UUID) async throws {}
    func removeFavorite(facilityId: UUID) async throws {}
    func fetchPlayers(ids: [UUID]) async throws -> [UUID: PlayerProfile] {
        DemoData.shared.players.filter { ids.contains($0.key) }
    }
    func fetchProfile(id: UUID) async throws -> Profile { DemoData.shared.profile }
    func rateHost(matchId: UUID, hostId: UUID, stars: Int) async throws {}
    func fetchRatedMatchIds() async throws -> Set<UUID> { [] }
    func fetchMyHostApplication() async throws -> HostApplication? { nil }
    func applyToHost(_ draft: HostApplicationDraft) async throws {}
}

// MARK: - Stats

struct DemoStatsService: StatsServicing {
    func fetchMyStats() async throws -> [GameStat] { DemoData.shared.stats }
    func fetchLoggedMatchIds() async throws -> Set<UUID> {
        // Mark the one past game the demo player was in as logged (used by My Games).
        Set(DemoData.shared.stats.map(\.matchId))
    }
    func fetchStat(matchId: UUID) async throws -> GameStat? {
        DemoData.shared.stats.first { $0.matchId == matchId }
    }
    func save(matchId: UUID, goals: Int, assists: Int, result: String?, selfRating: Int?, cleanSheet: Bool) async throws {}
}

// MARK: - Payments

struct DemoPaymentService: PaymentServicing {
    func payAndJoin(
        matchId: UUID,
        quote: PaymentQuote,
        position: PlayerPosition,
        note: String?,
        onProgress: @escaping @MainActor (PaymentProgress) -> Void
    ) async throws {
        onProgress(.creatingPayment)
        onProgress(.awaitingPayment)
        onProgress(.confirmingReservation)
    }
    func previewRefund(matchId: UUID) async throws -> (amount: Decimal, tier: RefundTier) { (0, .none) }
    func leavePaidMatch(matchId: UUID) async throws -> Decimal { 0 }
    func payForClaim(
        matchId: UUID,
        quote: PaymentQuote,
        onProgress: @escaping @MainActor (PaymentProgress) -> Void
    ) async throws {}
    func fetchPaymentHistory() async throws -> [PaymentRecord] { [] }
    func fetchLatestPaymentStates(matchIds: [UUID]) async throws -> [UUID: PaymentRecoveryStatus] { [:] }
}

// MARK: - Thin wrappers

struct DemoSession: SessionProviding {
    func currentUserID() async -> UUID? { DemoData.shared.userId }
}

struct DemoNotifications: NotificationScheduling {
    func requestAuthorization() async -> Bool { false }
    func scheduleGameReminder(id: String, title: String, body: String, at date: Date, matchId: UUID) async {}
    func cancelGameReminder(id: String) {}
}

struct DemoCalendar: CalendarWriting {
    func addEvent(title: String, location: String?, start: Date, end: Date, notes: String?) async -> Bool { true }
}

struct DemoLocation: LocationProviding {
    // nil → the Games feed groups by Today / Tomorrow (with headers) rather than the
    // flattened nearest-first list. The map reads facility coordinates directly.
    func requestCurrentLocation() async -> CLLocationCoordinate2D? { nil }
}

struct DemoReviewPrompt: ReviewPromptServicing {
    var hasRequestedReview: Bool { true }   // never fire the rating sheet during capture
    func requestReview() {}
}
#endif
