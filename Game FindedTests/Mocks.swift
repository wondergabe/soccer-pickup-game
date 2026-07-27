//
//  Mocks.swift
//  Game FindedTests
//
//  Recording mocks for the service protocols + small model factories, so tests
//  assert behavior (call counts / args) without touching the network.
//

import Foundation
import CoreLocation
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
        isAdmin: Bool? = false,
        bio: String? = nil,
        gamesPlayed: Int? = nil,
        hostedGamesCount: Int? = nil,
        onboardingCompleted: Bool? = false,
        prefs: PlayerPrefs? = nil
    ) -> Profile {
        Profile(id: id, displayName: displayName,
                preferredPosition: preferredPosition.map(PlayerPosition.init(normalizing:)),
                avatarURL: nil, skillLevel: nil, isHost: isHost,
                hostRating: hostRating, hostRatingCount: hostRatingCount, isAdmin: isAdmin,
                bio: bio, gamesPlayed: gamesPlayed, hostedGamesCount: hostedGamesCount,
                onboardingCompleted: onboardingCompleted, prefs: prefs)
    }

    /// Saved matchmaking preferences with a few defaults filled in.
    static func playerPrefs(
        preferredDays: [Int] = [1, 3, 5],
        preferredTimesOfDay: [String] = ["evening"],
        defaultPosition: String? = "cm",
        defaultNote: String? = "First-timer, might be 5 min late"
    ) -> PlayerPrefs {
        PlayerPrefs(preferredDays: preferredDays, preferredTimesOfDay: preferredTimesOfDay,
                    defaultPosition: defaultPosition.map(PlayerPosition.init(normalizing:)),
                    defaultNote: defaultNote)
    }

    /// A roster player with the light social-proof signals (skill + tenure), plus
    /// optional host-trust fields for building the host of a game.
    static func player(
        id: UUID = UUID(),
        name: String? = "Sam",
        skill: String? = nil,
        gamesPlayed: Int? = nil,
        hostRating: Double? = nil,
        hostRatingCount: Int? = nil,
        hostedGamesCount: Int? = nil
    ) -> PlayerProfile {
        PlayerProfile(id: id, displayName: name, avatarURL: nil,
                      skillLevel: skill, gamesPlayed: gamesPlayed,
                      hostRating: hostRating, hostRatingCount: hostRatingCount,
                      hostedGamesCount: hostedGamesCount)
    }

    static func paymentRecord(amountCents: Int = 1500, status: String = "succeeded",
                              refundedCents: Int? = nil, refundStatus: String? = nil,
                              facility: String = "Castle Rock Indoor",
                              start: Date = Date()) -> PaymentRecord {
        PaymentRecord(
            id: UUID(), amountCents: amountCents, currency: "usd", status: status,
            refundedCents: refundedCents, refundStatus: refundStatus, createdAt: start,
            match: PaymentRecord.MatchRef(
                slot: PaymentRecord.SlotRef(startTime: start, facility: PaymentRecord.FacilityRef(name: facility))
            )
        )
    }

    static func reconciliationFinding(
        id: UUID = UUID(),
        kind: String = "refund_mismatch",
        severity: String = "error",
        stripeAmountCents: Int? = 1_500,
        ledgerAmountCents: Int? = 0,
        resolved: Bool = false
    ) -> ReconciliationFinding {
        ReconciliationFinding(
            id: id,
            runDate: "2026-07-25",
            kind: kind,
            severity: severity,
            stripeAmountCents: stripeAmountCents,
            ledgerAmountCents: ledgerAmountCents,
            detail: "Refunded amount differs between Stripe and the Supabase ledger.",
            resolved: resolved,
            resolutionNote: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastSeenAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
    }

    /// A logged stat line with an embedded match (slot start + facility + the
    /// player's own roster entry) so streak/badge logic can read everything it needs.
    static func gameStat(playerId: UUID = UUID(), start: Date = Date(),
                         goals: Int = 0, assists: Int = 0, result: String? = nil,
                         cleanSheet: Bool = false, position: String = "cm",
                         facilityId: UUID = UUID()) -> GameStat {
        let facility = Facility(id: facilityId, name: "Facility", address: nil, city: nil,
                                latitude: nil, longitude: nil, contactPhone: nil, photoURL: nil,
                                status: .active, entrancePhotoURL: nil, gateCode: nil,
                                parkingLatitude: nil, parkingLongitude: nil, parkingNote: nil)
        let slot = Slot(id: UUID(), facilityId: facilityId, startTime: start,
                        endTime: start.addingTimeInterval(5400), fieldSize: "6v6",
                        basePrice: 0, status: "open", facility: facility)
        let entry = RosterEntry(playerId: playerId, status: "confirmed", createdAt: start,
                                position: PlayerPosition(normalizing: position),
                                note: nil, paymentDeadline: nil)
        let match = Match(id: UUID(), slotId: slot.id, hostId: UUID(), skillLevel: "all",
                          genderMix: "coed", playerCap: 12, minPlayers: 0, description: nil,
                          status: "open", slot: slot, reservations: [entry])
        return GameStat(id: UUID(), matchId: match.id, playerId: playerId, goals: goals,
                        assists: assists, result: result, selfRating: nil,
                        cleanSheet: cleanSheet, match: match)
    }

    /// A roster entry for the given player. `status` may be confirmed / waitlist /
    /// pending_payment; `paymentDeadline` matters only for the last.
    static func reservation(playerId: UUID, status: String = "confirmed",
                            createdAt: Date = Date(), paymentDeadline: Date? = nil) -> RosterEntry {
        RosterEntry(playerId: playerId, status: status, createdAt: createdAt,
                    position: .midfield, note: nil, paymentDeadline: paymentDeadline)
    }

    static func application(status: String) -> HostApplication {
        HostApplication(id: UUID(), userId: UUID(), message: "Let me host", status: status, createdAt: Date())
    }

    /// A fully-valid draft — the requirements matrix flips one field at a time off this.
    static func hostDraft() -> HostApplicationDraft {
        HostApplicationDraft(
            pitch: "I've organized weekly 6v6 games for two years.",
            phone: "555-123-4567",
            city: "Castle Rock",
            postalCode: "80104",
            frequency: .weekly,
            isAdult: true,
            agreedConduct: true,
            agreedLiability: true
        )
    }

    static func facility(name: String = "Castle Rock Indoor",
                         latitude: Double? = nil,
                         longitude: Double? = nil,
                         status: FacilityStatus = .active) -> Facility {
        Facility(id: UUID(), name: name, address: nil, city: "Castle Rock",
                 latitude: latitude, longitude: longitude, contactPhone: nil, photoURL: nil,
                 status: status,
                 entrancePhotoURL: nil, gateCode: nil,
                 parkingLatitude: nil, parkingLongitude: nil, parkingNote: nil)
    }

    static func field(facilityId: UUID = UUID(), isActive: Bool = true) -> Field {
        Field(id: UUID(), facilityId: facilityId, name: "Pod 1", size: "6v6",
              surface: nil, defaultPrice: 180, isActive: isActive)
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

    static func match(id: UUID = UUID(), startInHours: Double = 24, confirmedUser: UUID? = nil,
                      confirmedCount: Int = 0,
                      pendingUser: UUID? = nil, waitlistUser: UUID? = nil,
                      joinedAt: Date? = nil, paymentDeadline: Date? = nil,
                      latitude: Double? = nil, longitude: Double? = nil,
                      basePrice: Double = 0, skillLevel: String = "all",
                      pricePerPlayerCents: Int? = nil,
                      facilityId: UUID = UUID(), fieldSize: String = "6v6",
                      surface: String? = nil,
                      hostId: UUID = UUID(),
                      status: String = "open") -> Match {
        let start = Date().addingTimeInterval(startInHours * 3600)
        let slot = Slot(id: UUID(), facilityId: facilityId, startTime: start, endTime: start.addingTimeInterval(5400),
                        fieldSize: fieldSize, basePrice: basePrice, status: "open",
                        facility: facility(latitude: latitude, longitude: longitude),
                        field: surface.map { SlotField(surface: $0) })
        var roster: [RosterEntry] = []
        for _ in 0..<confirmedCount {
            roster.append(RosterEntry(playerId: UUID(), status: "confirmed",
                                      createdAt: Date(), position: .midfield, note: nil, paymentDeadline: nil))
        }
        if let user = confirmedUser {
            roster.append(RosterEntry(playerId: user, status: "confirmed",
                                      createdAt: joinedAt ?? Date(), position: .midfield, note: nil, paymentDeadline: nil))
        }
        if let user = pendingUser {
            roster.append(RosterEntry(playerId: user, status: "pending_payment",
                                      createdAt: joinedAt ?? Date(), position: .midfield, note: nil,
                                      paymentDeadline: paymentDeadline))
        }
        if let user = waitlistUser {
            roster.append(RosterEntry(playerId: user, status: "waitlist",
                                      createdAt: joinedAt ?? Date(), position: .midfield, note: nil,
                                      paymentDeadline: nil))
        }
        let retailCents = pricePerPlayerCents ?? 1_499
        return Match(
            id: id,
            slotId: slot.id,
            hostId: hostId,
            skillLevel: skillLevel,
            genderMix: "coed",
            playerCap: 12,
            minPlayers: 0,
            description: nil,
            status: status,
            pricePerPlayerCents: retailCents,
            pricingSnapshotId: UUID(),
            pricingVersion: 1,
            slot: slot,
            reservations: roster
        )
    }
}

// MARK: - MockMatchService

@MainActor
final class MockMatchService: MatchServicing {
    var openMatchesResult: Result<[Match], Error> = .success([])
    var mutationError: Error?

    private(set) var hostCallCount = 0
    private(set) var joinWaitlistCallCount = 0
    private(set) var leaveCallCount = 0
    private(set) var cancelCallCount = 0
    private(set) var updateCallCount = 0

    func fetchOpenMatches() async throws -> [Match] { try openMatchesResult.get() }
    func hostMatch(slotId: UUID, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async throws {
        if let mutationError { throw mutationError }; hostCallCount += 1
    }
    func joinWaitlist(matchId: UUID, position: PlayerPosition, note: String?) async throws {
        if let mutationError { throw mutationError }; joinWaitlistCallCount += 1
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

// MARK: - MockPaymentService

@MainActor
final class MockPaymentService: PaymentServicing {
    /// Set to a `PaymentError` (e.g. `.cancelled` / `.failed`) to simulate a failure.
    var payError: Error?
    /// Simulates a failure after payment UI completes but before Supabase confirms
    /// the reservation.
    var payErrorAfterProgress: Error?
    /// Holds the first payment call open so concurrency tests can attempt a
    /// second join while the per-game state is processing.
    var suspendPayAndJoin = false
    /// Server-computed refund preview to hand back.
    var previewRefundResult: (amount: Decimal, tier: RefundTier) = (amount: 0, tier: .none)
    var previewRefundError: Error?
    /// Refund amount returned by an executed leave.
    var leaveRefund: Decimal = 0
    var leaveError: Error?
    /// Set to simulate a claim-payment failure (e.g. `.cancelled`).
    var claimError: Error?
    /// Payment history to return.
    var historyResult: Result<[PaymentRecord], Error> = .success([])
    /// Server-ledger recovery states returned on feed load.
    var recoveryResult: Result<[UUID: PaymentRecoveryStatus], Error> = .success([:])

    private(set) var payAndJoinCallCount = 0
    private(set) var lastArgs: (
        matchId: UUID,
        expectedPriceCents: Int,
        pricingVersion: Int,
        position: String,
        note: String?
    )?
    private(set) var previewRefundCallCount = 0
    private(set) var leavePaidMatchCallCount = 0
    private(set) var payForClaimCallCount = 0
    private(set) var lastPreviewMatchId: UUID?
    private(set) var lastLeaveMatchId: UUID?
    private(set) var lastClaimMatchId: UUID?
    /// Ordered log of calls, so tests can assert e.g. preview precedes leave.
    private(set) var callLog: [String] = []
    private var payAndJoinStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var suspendedPayAndJoin: CheckedContinuation<Void, Never>?

    func payAndJoin(
        matchId: UUID,
        quote: PaymentQuote,
        position: PlayerPosition,
        note: String?,
        onProgress: @escaping @MainActor (PaymentProgress) -> Void
    ) async throws {
        if let payError { throw payError }
        onProgress(.creatingPayment)
        payAndJoinCallCount += 1
        lastArgs = (matchId, quote.amountCents, quote.version, position.rawValue, note)
        callLog.append("join")
        payAndJoinStartWaiters.forEach { $0.resume() }
        payAndJoinStartWaiters.removeAll()
        if suspendPayAndJoin {
            await withCheckedContinuation { suspendedPayAndJoin = $0 }
        }
        onProgress(.awaitingPayment)
        onProgress(.confirmingReservation)
        if let payErrorAfterProgress { throw payErrorAfterProgress }
    }

    func waitUntilPayAndJoinStarted() async {
        guard payAndJoinCallCount == 0 else { return }
        await withCheckedContinuation { payAndJoinStartWaiters.append($0) }
    }

    func resumePayAndJoin() {
        suspendPayAndJoin = false
        suspendedPayAndJoin?.resume()
        suspendedPayAndJoin = nil
    }

    func previewRefund(matchId: UUID) async throws -> (amount: Decimal, tier: RefundTier) {
        if let previewRefundError { throw previewRefundError }
        previewRefundCallCount += 1
        lastPreviewMatchId = matchId
        callLog.append("preview")
        return previewRefundResult
    }

    func leavePaidMatch(matchId: UUID) async throws -> Decimal {
        if let leaveError { throw leaveError }
        leavePaidMatchCallCount += 1
        lastLeaveMatchId = matchId
        callLog.append("leave")
        return leaveRefund
    }

    func payForClaim(
        matchId: UUID,
        quote: PaymentQuote,
        onProgress: @escaping @MainActor (PaymentProgress) -> Void
    ) async throws {
        if let claimError { throw claimError }
        onProgress(.creatingPayment)
        onProgress(.awaitingPayment)
        onProgress(.confirmingReservation)
        payForClaimCallCount += 1
        lastClaimMatchId = matchId
        callLog.append("claim")
    }

    private(set) var fetchHistoryCallCount = 0
    private(set) var fetchRecoveryCallCount = 0

    func fetchPaymentHistory() async throws -> [PaymentRecord] {
        fetchHistoryCallCount += 1
        return try historyResult.get()
    }

    func fetchLatestPaymentStates(
        matchIds: [UUID]
    ) async throws -> [UUID: PaymentRecoveryStatus] {
        fetchRecoveryCallCount += 1
        return try recoveryResult.get().filter { matchIds.contains($0.key) }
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
    var stat: GameStat?
    private(set) var saveCallCount = 0
    func fetchMyStats() async throws -> [GameStat] { [] }
    func fetchLoggedMatchIds() async throws -> Set<UUID> { try loggedResult.get() }
    func fetchStat(matchId: UUID) async throws -> GameStat? { stat }
    func save(matchId: UUID, goals: Int, assists: Int, result: String?, selfRating: Int?, cleanSheet: Bool) async throws {
        saveCallCount += 1
    }
}

// MARK: - MockHealthSessionService

@MainActor
final class MockHealthSessionService: HealthSessionServicing {
    var isAvailable = true
    var authorizationRequested = false
    var candidates: [HealthWorkoutCandidate] = []
    var metrics: [UUID: HealthSessionMetrics] = [:]
    private(set) var workoutQueryCount = 0
    private(set) var metricsQueryCount = 0

    func requestAuthorization() async throws {
        authorizationRequested = true
    }

    func soccerWorkouts(from start: Date, to end: Date) async throws -> [HealthWorkoutCandidate] {
        workoutQueryCount += 1
        return candidates
    }

    func metrics(for workout: HealthWorkoutCandidate) async throws -> HealthSessionMetrics {
        metricsQueryCount += 1
        guard let value = metrics[workout.id] else { throw TestError.notStubbed }
        return value
    }
}

final class MockHealthWorkoutLinkStore: HealthWorkoutLinkStoring {
    private var links: [UUID: UUID] = [:]

    func workoutID(for matchID: UUID) -> UUID? {
        links[matchID]
    }

    func setWorkoutID(_ workoutID: UUID, for matchID: UUID) {
        links[matchID] = workoutID
    }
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
    private(set) var scheduled: [(id: String, date: Date, matchId: UUID)] = []
    private(set) var cancelledIds: [String] = []

    func requestAuthorization() async -> Bool { true }
    func scheduleGameReminder(id: String, title: String, body: String, at date: Date, matchId: UUID) async {
        scheduled.append((id, date, matchId))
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

// MARK: - MockLocationService

@MainActor
final class MockLocationService: LocationProviding {
    /// The fix to hand back; nil simulates denied/unavailable.
    var coordinate: CLLocationCoordinate2D?
    private(set) var requestCount = 0

    init(coordinate: CLLocationCoordinate2D? = nil) {
        self.coordinate = coordinate
    }

    func requestCurrentLocation() async -> CLLocationCoordinate2D? {
        requestCount += 1
        return coordinate
    }
}

// MARK: - MockReviewPromptService

@MainActor
final class MockReviewPromptService: ReviewPromptServicing {
    var hasRequestedReview = false
    private(set) var requestReviewCallCount = 0

    func requestReview() {
        requestReviewCallCount += 1
        hasRequestedReview = true   // matches the real service: one ask, ever
    }
}

// MARK: - MockProfileService

@MainActor
final class MockProfileService: ProfileServicing {
    var myProfileResult: Result<Profile, Error> = .failure(TestError.notStubbed)
    var hostApplicationResult: Result<HostApplication?, Error> = .success(nil)
    var favoritesResult: Result<Set<UUID>, Error> = .success([])
    /// When set, the prefs/onboarding/favorite mutations throw it (error-path tests).
    var mutationError: Error?

    private(set) var fetchMyProfileCallCount = 0
    private(set) var fetchMyHostApplicationCallCount = 0
    private(set) var applyToHostDrafts: [HostApplicationDraft] = []
    private(set) var updatedProfiles: [(displayName: String, preferredPosition: String?)] = []
    private(set) var updatedAvatarPresets: [String?] = []
    private(set) var updatedPrefs: [PlayerPrefs] = []
    private(set) var setOnboardingCompletedCallCount = 0
    private(set) var favoriteFacilityIdsCallCount = 0
    private(set) var addedFavorites: [UUID] = []
    private(set) var removedFavorites: [UUID] = []

    func fetchMyProfile() async throws -> Profile {
        fetchMyProfileCallCount += 1
        return try myProfileResult.get()
    }
    func fetchMyHostApplication() async throws -> HostApplication? {
        fetchMyHostApplicationCallCount += 1
        return try hostApplicationResult.get()
    }
    func applyToHost(_ draft: HostApplicationDraft) async throws {
        if let mutationError { throw mutationError }
        applyToHostDrafts.append(draft)
    }

    func updatePrefs(_ prefs: PlayerPrefs) async throws {
        if let mutationError { throw mutationError }
        updatedPrefs.append(prefs)
    }
    func setOnboardingCompleted() async throws {
        if let mutationError { throw mutationError }
        setOnboardingCompletedCallCount += 1
    }
    func favoriteFacilityIds() async throws -> Set<UUID> {
        favoriteFacilityIdsCallCount += 1
        return try favoritesResult.get()
    }
    func addFavorite(facilityId: UUID) async throws {
        if let mutationError { throw mutationError }
        addedFavorites.append(facilityId)
    }
    func removeFavorite(facilityId: UUID) async throws {
        if let mutationError { throw mutationError }
        removedFavorites.append(facilityId)
    }

    func updateProfile(displayName: String, preferredPosition: PlayerPosition?, avatarPreset: String?) async throws {
        if let mutationError { throw mutationError }
        updatedProfiles.append((displayName, preferredPosition?.rawValue))
        updatedAvatarPresets.append(avatarPreset)
    }

    // Unused-by-these-tests stubs
    func fetchIsHost() async throws -> Bool { (try? myProfileResult.get().isHost) ?? false }
    func fetchPlayers(ids: [UUID]) async throws -> [UUID: PlayerProfile] { [:] }
    func fetchProfile(id: UUID) async throws -> Profile { try myProfileResult.get() }
    func rateHost(matchId: UUID, hostId: UUID, stars: Int) async throws {}
    func fetchRatedMatchIds() async throws -> Set<UUID> { [] }
}

// Facility configuration writes remain in the getkickr.com portal. The app keeps
// the narrow owner-only manager approval mutation plus the operator read surface.

// MARK: - MockFacilityAdminService

@MainActor
final class MockFacilityAdminService: FacilityAdminServicing {
    var managedResult: Result<[Facility], Error> = .success([])
    var managerAssignmentsResult: Result<[FacilityManagerAssignment], Error> = .success([])
    var managerApprovalError: Error?
    var dashboardResult: Result<FacilityDashboard, Error> = .failure(TestError.notStubbed)
    var earningsResult: Result<FacilityEarnings, Error> = .failure(TestError.notStubbed)
    var utilizationResult: Result<[FacilityUtilizationBucket], Error> = .success([])
    var residencyCandidatesResult: Result<[ResidencyCandidate], Error> = .success([])
    var recurringSeriesResult: Result<[RecurringGameSeries], Error> = .success([])
    var residencyMutationError: Error?

    private(set) var managedCallCount = 0
    private(set) var managerAssignmentsCallCount = 0
    private(set) var managerApprovalCalls: [(email: String, facilityId: UUID)] = []
    private(set) var dashboardCallCount = 0
    private(set) var earningsCallCount = 0
    private(set) var utilizationCallCount = 0
    private(set) var candidatesCallCount = 0
    private(set) var seriesCallCount = 0
    private(set) var requestedPeriods: [EarningsPeriod] = []
    private(set) var lastUtilizationWeeks: Int?
    private(set) var approvalCalls: [(facilityId: UUID, sourceMatchId: UUID)] = []
    private(set) var endedResidencyIds: [UUID] = []

    func managedFacilities() async throws -> [Facility] {
        managedCallCount += 1
        return try managedResult.get()
    }
    func facilityManagerAssignments() async throws -> [FacilityManagerAssignment] {
        managerAssignmentsCallCount += 1
        return try managerAssignmentsResult.get()
    }
    func approveFacilityManager(email: String, facilityId: UUID) async throws {
        if let managerApprovalError { throw managerApprovalError }
        managerApprovalCalls.append((email, facilityId))
    }
    func dashboard(facilityId: UUID) async throws -> FacilityDashboard {
        dashboardCallCount += 1
        return try dashboardResult.get()
    }
    func earnings(facilityId: UUID, period: EarningsPeriod) async throws -> FacilityEarnings {
        earningsCallCount += 1
        requestedPeriods.append(period)
        return try earningsResult.get()
    }
    func utilization(facilityId: UUID, weeks: Int) async throws -> [FacilityUtilizationBucket] {
        utilizationCallCount += 1
        lastUtilizationWeeks = weeks
        return try utilizationResult.get()
    }
    func residencyCandidates(facilityId: UUID) async throws -> [ResidencyCandidate] {
        candidatesCallCount += 1
        return try residencyCandidatesResult.get()
    }
    func recurringGameSeries(facilityId: UUID) async throws -> [RecurringGameSeries] {
        seriesCallCount += 1
        return try recurringSeriesResult.get()
    }
    func approveResidency(facilityId: UUID, sourceMatchId: UUID) async throws {
        if let residencyMutationError { throw residencyMutationError }
        approvalCalls.append((facilityId, sourceMatchId))
    }
    func endResidency(id: UUID) async throws {
        if let residencyMutationError { throw residencyMutationError }
        endedResidencyIds.append(id)
    }
}

// MARK: - MockReconciliationService

@MainActor
final class MockReconciliationService: ReconciliationServicing {
    var findingsResult: Result<[ReconciliationFinding], Error> = .success([])
    var mutationError: Error?
    private(set) var fetchCallCount = 0
    private(set) var resolutionCalls: [(resolved: Bool, id: UUID, note: String?)] = []

    func fetchFindings() async throws -> [ReconciliationFinding] {
        fetchCallCount += 1
        return try findingsResult.get()
    }

    func setResolved(_ resolved: Bool, findingId: UUID, note: String?) async throws {
        if let mutationError { throw mutationError }
        resolutionCalls.append((resolved, findingId, note))
    }
}

// MARK: - Facility reporting fixtures

extension Fixtures {
    static func facilityDashboard(
        upcomingOpenSlots: Int = 8,
        claimedMatchesUpcoming: Int = 5,
        confirmedPlayers7d: Int = 42,
        fillRate7d: Double = 0.8125
    ) -> FacilityDashboard {
        FacilityDashboard(upcomingOpenSlots: upcomingOpenSlots,
                          claimedMatchesUpcoming: claimedMatchesUpcoming,
                          confirmedPlayers7d: confirmedPlayers7d,
                          fillRate7d: fillRate7d)
    }

    static func facilityEarnings(
        grossCents: Int = 120_000,
        refundedCents: Int = 5_000,
        gamesRun: Int = 9,
        playersServed: Int = 61,
        recoveredOffpeakCents: Int = 30_000,
        unsoldCents: Int = 18_000
    ) -> FacilityEarnings {
        FacilityEarnings(periodStart: Date(timeIntervalSince1970: 1_700_000_000),
                         grossCents: grossCents, refundedCents: refundedCents,
                         gamesRun: gamesRun, playersServed: playersServed,
                         recoveredOffpeakCents: recoveredOffpeakCents, unsoldCents: unsoldCents)
    }

    static func utilizationBucket(
        fieldId: UUID = UUID(), fieldName: String = "Pod 1",
        dow: Int = 2, hourStart: Int = 20,
        slotCount: Int = 4, claimedCount: Int = 0,
        filledCount: Int = 0, selloutCount: Int = 0,
        grossCents: Int = 0, unsoldCents: Int = 72_000
    ) -> FacilityUtilizationBucket {
        FacilityUtilizationBucket(fieldId: fieldId, fieldName: fieldName, dow: dow,
                                  hourStart: hourStart, slotCount: slotCount,
                                  claimedCount: claimedCount, filledCount: filledCount,
                                  selloutCount: selloutCount, grossCents: grossCents,
                                  unsoldCents: unsoldCents)
    }

    static func residencyCandidate(
        sourceMatchId: UUID = UUID(),
        streakLength: Int = 3,
        avgFill: Double = 0.96
    ) -> ResidencyCandidate {
        ResidencyCandidate(
            hostId: UUID(), hostName: "Gabe", fieldId: UUID(), fieldName: "Pod 1",
            weekday: 2, startMinute: 1_200, durationMinutes: 90, playerCap: 12,
            streakLength: streakLength, avgFill: avgFill, netRevenueCents: 42_000,
            sourceMatchId: sourceMatchId
        )
    }

    static func recurringSeries(
        id: UUID = UUID(),
        status: String = "active"
    ) -> RecurringGameSeries {
        RecurringGameSeries(
            id: id, hostName: "Gabe", fieldName: "Pod 1", weekday: 2,
            startMinute: 1_200, playerCap: 12, status: status,
            nextGameAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }
}

// MARK: - MockLegalService

/// Recording legal-service double.
@MainActor
final class MockLegalService: LegalServicing {
    var acceptancesResult: Result<[TermsAcceptance], Error> = .success([])
    var deletionPolicyResult: Result<AccountDeletionPolicy, Error> = .failure(TestError.notStubbed)
    var deleteAccountError: Error?
    var recordError: Error?

    private(set) var fetchAcceptancesCallCount = 0
    private(set) var recordSignupCallCount = 0
    private(set) var deleteAccountCallCount = 0

    func fetchAcceptances() async throws -> [TermsAcceptance] {
        fetchAcceptancesCallCount += 1
        return try acceptancesResult.get()
    }

    func recordSignupAcceptance() async throws {
        recordSignupCallCount += 1
        if let recordError { throw recordError }
    }

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy {
        try deletionPolicyResult.get()
    }

    func deleteAccount() async throws {
        deleteAccountCallCount += 1
        if let deleteAccountError { throw deleteAccountError }
    }
}
