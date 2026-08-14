//
//  GamesViewModelTests.swift
//  Game FindedTests
//
//  Exercises the core Games view model against mocks — load, and the reminder /
//  calendar behavior added with the reminders feature.
//

import Testing
import Foundation
import CoreLocation
@testable import Game_Finded

@MainActor
struct GamesViewModelTests {

    private func makeVM(
        match: MockMatchService? = nil,
        slot: MockSlotService? = nil,
        stats: MockStatsService? = nil,
        profile: MockProfileService? = nil,
        session: MockSession? = nil,
        notifications: MockNotificationService? = nil,
        calendar: MockCalendarService? = nil,
        location: MockLocationService? = nil,
        payments: MockPaymentService? = nil
    ) -> GamesViewModel {
        GamesViewModel(
            matchService: match ?? MockMatchService(),
            slotService: slot ?? MockSlotService(),
            profileService: profile ?? MockProfileService(),
            statsService: stats ?? MockStatsService(),
            session: session ?? MockSession(),
            notifications: notifications ?? MockNotificationService(),
            calendar: calendar ?? MockCalendarService(),
            location: location ?? MockLocationService(),
            payments: payments ?? MockPaymentService()
        )
    }

    // MARK: Load

    @Test func loadHappy_setsMatchesAndUser() async {
        let match = MockMatchService()
        match.openMatchesResult = .success([Fixtures.match(), Fixtures.match()])
        let session = MockSession()
        let vm = makeVM(match: match, session: session)

        await vm.load()

        if case .loaded = vm.state {} else { Issue.record("Expected .loaded, got \(vm.state)") }
        #expect(vm.matches.count == 2)
        #expect(vm.currentUserId == session.userID)
    }

    @Test func loadMatchesFailure_setsError() async {
        let match = MockMatchService()
        match.openMatchesResult = .failure(TestError.notStubbed)
        let vm = makeVM(match: match)

        await vm.load()

        if case .error = vm.state {} else { Issue.record("Expected .error, got \(vm.state)") }
    }

    @Test func loadHostInventoryFailure_doesNotBlockPlayerCheckout() async {
        let game = Fixtures.match()
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let slots = MockSlotService()
        slots.slotsResult = .failure(TestError.notStubbed)
        let payments = MockPaymentService()
        let vm = makeVM(match: match, slot: slots, payments: payments)

        await vm.load()
        let joined = await vm.join(game, position: .midfield, note: nil)

        #expect(vm.hasVerifiedLatest)
        #expect(joined)
        #expect(payments.payAndJoinCallCount == 1)
    }

    @Test func load_recoversInterruptedPaymentFromSupabaseLedger() async {
        let game = Fixtures.match()
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let payments = MockPaymentService()
        payments.recoveryResult = .success([game.id: .pending])
        let vm = makeVM(match: match, payments: payments)

        await vm.load()

        #expect(vm.hasVerifiedLatest)
        #expect(vm.joinState(for: game.id) == .paymentPending)
        #expect(payments.fetchRecoveryCallCount == 1)
    }

    @Test func load_failedAttemptRemainsImmediatelyRetryable() async {
        let game = Fixtures.match()
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let payments = MockPaymentService()
        payments.recoveryResult = .success([game.id: .failed])
        let vm = makeVM(match: match, payments: payments)
        await vm.load()

        if case .failed = vm.joinState(for: game.id) {} else {
            Issue.record("Expected a retryable failed payment state.")
        }

        let joined = await vm.join(game, position: .midfield, note: nil)
        #expect(joined)
        #expect(payments.payAndJoinCallCount == 1)
    }

    @Test func load_paymentRecoveryFailureDisablesPaidMutation() async {
        let game = Fixtures.match()
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let payments = MockPaymentService()
        payments.recoveryResult = .failure(TestError.notStubbed)
        let vm = makeVM(match: match, payments: payments)

        await vm.load()
        let joined = await vm.join(game, position: .midfield, note: nil)

        #expect(!vm.hasVerifiedLatest)
        #expect(joined == false)
        #expect(payments.payAndJoinCallCount == 0)
        if case .error = vm.state {} else {
            Issue.record("Expected feed verification to fail closed.")
        }
    }

    @Test func load_confirmedReservationWinsOverStalePaymentRecovery() async {
        let session = MockSession()
        let game = Fixtures.match(confirmedUser: session.userID)
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let payments = MockPaymentService()
        payments.recoveryResult = .success([game.id: .pending])
        let vm = makeVM(match: match, session: session, payments: payments)

        await vm.load()

        #expect(vm.joinState(for: game.id) == .confirmed)
    }

    // MARK: Join → schedule reminder

    @Test func join_futureGame_schedulesGameAndHealthTrackingReminders() async {
        let match = MockMatchService()
        let notifications = MockNotificationService()
        let game = Fixtures.match(startInHours: 24)
        let vm = makeVM(match: match, notifications: notifications)
        match.openMatchesResult = .success([game])
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(notifications.scheduled.contains { $0.id == game.id.uuidString })
        #expect(notifications.scheduled.contains { $0.id == "health-\(game.id.uuidString)" })
    }

    @Test func join_gameSoonerThanTwoHours_stillSchedulesFifteenMinuteHealthReminder() async {
        let notifications = MockNotificationService()
        let game = Fixtures.match(startInHours: 1)   // remind-at is in the past
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, notifications: notifications)
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(notifications.scheduled.count == 1)
        #expect(notifications.scheduled.first?.id == "health-\(game.id.uuidString)")
        let expected = game.slot!.startTime.addingTimeInterval(-15 * 60)
        #expect(abs((notifications.scheduled.first?.date ?? .distantPast).timeIntervalSince(expected)) < 1)
    }

    @Test func join_failure_setsErrorAndDoesNotSchedule() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        payments.payError = TestError.notStubbed
        let notifications = MockNotificationService()
        let game = Fixtures.match()
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, notifications: notifications, payments: payments)
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(notifications.scheduled.isEmpty)
        #expect(vm.actionError != nil)
    }

    // MARK: Paid join → Apple Pay

    @Test func join_paidGame_usesPaymentAndSchedules() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        let notifications = MockNotificationService()
        let game = Fixtures.match(startInHours: 24, pricePerPlayerCents: 1_499)
        let vm = makeVM(match: match, notifications: notifications, payments: payments)
        match.openMatchesResult = .success([game])
        await vm.load()

        await vm.join(game, position: .midfield, note: "hi")

        #expect(payments.payAndJoinCallCount == 1)
        #expect(payments.lastArgs?.matchId == game.id)
        #expect(payments.lastArgs?.expectedPriceCents == 1_499)
        #expect(payments.lastArgs?.pricingVersion == game.pricingVersion)
        #expect(notifications.scheduled.contains { $0.id == game.id.uuidString })
        #expect(vm.actionError == nil)
        #expect(vm.joinState(for: game.id) == .confirmed)
    }

    @Test func join_doubleTap_startsOnlyOnePaymentAttempt() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        payments.suspendPayAndJoin = true
        let game = Fixtures.match(startInHours: 24)
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, payments: payments)
        await vm.load()

        let firstJoin = Task {
            await vm.join(game, position: .midfield, note: "Keep this input")
        }
        await payments.waitUntilPayAndJoinStarted()

        #expect(vm.joinState(for: game.id) == .creatingPayment)
        let secondResult = await vm.join(game, position: .goalkeeper, note: "Duplicate")
        #expect(secondResult == false)
        #expect(payments.payAndJoinCallCount == 1)

        payments.resumePayAndJoin()
        #expect(await firstJoin.value == true)
        #expect(payments.payAndJoinCallCount == 1)
    }

    @Test func join_confirmationVerificationFailure_neverReportsSuccess() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        let notifications = MockNotificationService()
        payments.payErrorAfterProgress = PaymentError.failed(
            "Your payment is being reconciled. Refresh this game to check your spot."
        )
        let game = Fixtures.match(startInHours: 24)
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, notifications: notifications, payments: payments)
        await vm.load()

        let result = await vm.join(game, position: .midfield, note: "Preserved by the sheet")

        #expect(result == false)
        if case .failed = vm.joinState(for: game.id) {} else {
            Issue.record("Expected confirmation verification failure to remain unconfirmed.")
        }
        #expect(notifications.scheduled.isEmpty)
    }

    @Test func join_paidGame_userCancels_isSilentNoOp() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        payments.payError = PaymentError.cancelled
        let notifications = MockNotificationService()
        let game = Fixtures.match(basePrice: 180)
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, notifications: notifications, payments: payments)
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(notifications.scheduled.isEmpty)
        #expect(vm.actionError == nil)   // cancelling Apple Pay is not an error
        #expect(vm.joinState(for: game.id) == .reviewing)
    }

    @Test func join_paidGame_failure_setsError() async {
        let payments = MockPaymentService()
        payments.payError = PaymentError.failed("Your card was declined.")
        let match = MockMatchService()
        let game = Fixtures.match(basePrice: 180)
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, payments: payments)
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(vm.actionError != nil)
        if case .failed = vm.joinState(for: game.id) {} else {
            Issue.record("Expected a retryable per-game failure state.")
        }
    }

    @Test func join_stalePrice_requiresRefreshAndNeverFallsBackToWholesale() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        payments.payError = PaymentError.priceChanged
        let vm = makeVM(match: match, payments: payments)
        let game = Fixtures.match(pricePerPlayerCents: 1_499)
        match.openMatchesResult = .success([game])
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(vm.actionError?.contains("price changed") == true)
    }

    @Test func join_missingSnapshot_isBlockedBeforeAnyJoinMutation() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        let vm = makeVM(match: match, payments: payments)
        var game = Fixtures.match(basePrice: 235)
        game.pricePerPlayerCents = nil
        game.pricingSnapshotId = nil
        game.pricingVersion = nil
        match.openMatchesResult = .success([game])
        await vm.load()

        await vm.join(game, position: .midfield, note: nil)

        #expect(payments.payAndJoinCallCount == 0)
        #expect(vm.actionError?.contains("unavailable") == true)
    }

    @Test func join_zeroPriceGame_isRejectedWithoutMutation() async {
        let match = MockMatchService()
        let payments = MockPaymentService()
        let vm = makeVM(match: match, payments: payments)
        let game = Fixtures.match(basePrice: 0, pricePerPlayerCents: 0)
        match.openMatchesResult = .success([game])
        await vm.load()

        await vm.join(
            game,
            position: .midfield,
            note: nil
        )

        #expect(payments.payAndJoinCallCount == 0)
        #expect(vm.actionError != nil)
    }

    // MARK: Leave / cancel → cancel reminder

    @Test func leave_cancelsReminder() async {
        let me = UUID()
        let session = MockSession(); session.userID = me
        let match = MockMatchService()
        let notifications = MockNotificationService()
        let game = Fixtures.match(confirmedUser: me, hostId: me)
        match.openMatchesResult = .success([game])
        let vm = makeVM(match: match, session: session, notifications: notifications)
        await vm.load()

        await vm.leave(game)

        #expect(notifications.cancelledIds.contains(game.id.uuidString))
        #expect(notifications.cancelledIds.contains("health-\(game.id.uuidString)"))
    }

    @Test func cancelMatch_cancelsReminderAndReturnsTrue() async {
        let notifications = MockNotificationService()
        let game = Fixtures.match()
        let vm = makeVM(notifications: notifications)

        let ok = await vm.cancelMatch(game)

        #expect(ok == true)
        #expect(notifications.cancelledIds.contains(game.id.uuidString))
        #expect(notifications.cancelledIds.contains("health-\(game.id.uuidString)"))
    }

    // MARK: Add to calendar

    @Test func addToCalendar_success() async {
        let calendar = MockCalendarService()
        calendar.addResult = true
        let vm = makeVM(calendar: calendar)

        let ok = await vm.addToCalendar(Fixtures.match())

        #expect(ok == true)
        #expect(calendar.addCallCount == 1)
    }

    @Test func addToCalendar_failureReturnsFalse() async {
        let calendar = MockCalendarService()
        calendar.addResult = false
        let vm = makeVM(calendar: calendar)

        let ok = await vm.addToCalendar(Fixtures.match())

        #expect(ok == false)
    }

    // MARK: Near-me — location grant / denial

    /// A user near Denver; games are placed north of them at growing distances.
    private static let userCoord = CLLocationCoordinate2D(latitude: 39.50, longitude: -105.00)

    private func grantedVM(_ match: MockMatchService? = nil) async -> GamesViewModel {
        let location = MockLocationService(coordinate: Self.userCoord)
        let vm = makeVM(match: match, location: location)
        await vm.requestLocation()
        return vm
    }

    @Test func requestLocation_granted_setsUserLocation() async {
        let location = MockLocationService(coordinate: Self.userCoord)
        let vm = makeVM(location: location)

        await vm.requestLocation()

        #expect(location.requestCount == 1)
        #expect(vm.userLocation?.latitude == Self.userCoord.latitude)
    }

    @Test func requestLocation_denied_leavesNilAndFeedStillLoads() async {
        let match = MockMatchService()
        match.openMatchesResult = .success([Fixtures.match(), Fixtures.match()])
        let location = MockLocationService(coordinate: nil)   // denied / unavailable
        let vm = makeVM(match: match, location: location)

        await vm.requestLocation()
        await vm.load()

        #expect(vm.userLocation == nil)
        if case .loaded = vm.state {} else { Issue.record("Expected .loaded, got \(vm.state)") }
        #expect(vm.matches.count == 2)
        // With no location, distances are unknown and sorting is a stable no-op.
        #expect(vm.distanceMiles(to: vm.matches[0]) == nil)
    }

    // MARK: Near-me — distance / sort / filter

    @Test func distanceMiles_nilWhenNoUserLocation() {
        let vm = makeVM()   // location never requested
        let game = Fixtures.match(latitude: 39.60, longitude: -105.00)

        #expect(vm.distanceMiles(to: game) == nil)
    }

    @Test func distanceMiles_nilWhenFacilityHasNoCoordinate() async {
        let vm = await grantedVM()
        let game = Fixtures.match()   // facility lat/lon nil

        #expect(vm.distanceMiles(to: game) == nil)
    }

    @Test func sortedByDistance_nearestFirst_noCoordinateLast() async {
        let vm = await grantedVM()
        let near = Fixtures.match(latitude: 39.51, longitude: -105.00)   // ~0.7 mi
        let mid  = Fixtures.match(latitude: 39.60, longitude: -105.00)   // ~6.9 mi
        let far  = Fixtures.match(latitude: 39.80, longitude: -105.00)   // ~20.7 mi
        let none = Fixtures.match()                                      // no coordinate

        let sorted = vm.sortedByDistance([far, none, near, mid])

        #expect(sorted.map(\.id) == [near.id, mid.id, far.id, none.id])
    }

    @Test func within_nilRadius_returnsAll() async {
        let vm = await grantedVM()
        let games = [Fixtures.match(latitude: 39.80, longitude: -105.00), Fixtures.match()]

        #expect(vm.matches(games, within: nil).count == 2)
    }

    @Test func within_radius_inclusiveBoundary() async {
        let vm = await grantedVM()
        let game = Fixtures.match(latitude: 39.60, longitude: -105.00)
        let exact = vm.distanceMiles(to: game)!

        // A game exactly at the radius is kept (inclusive)...
        #expect(vm.matches([game], within: exact).count == 1)
        // ...but excluded once the radius dips just below it.
        #expect(vm.matches([game], within: exact - 0.01).isEmpty)
    }

    @Test func within_radius_dropsFarAndNoCoordinateGames() async {
        let vm = await grantedVM()
        let near = Fixtures.match(latitude: 39.51, longitude: -105.00)   // ~0.7 mi
        let far  = Fixtures.match(latitude: 39.80, longitude: -105.00)   // ~20.7 mi
        let none = Fixtures.match()                                      // unknown distance

        let filtered = vm.matches([near, far, none], within: 5)

        #expect(filtered.map(\.id) == [near.id])
    }

    @Test func within_radius_emptyWhenAllBeyond() async {
        let vm = await grantedVM()
        let games = [
            Fixtures.match(latitude: 39.80, longitude: -105.00),
            Fixtures.match(latitude: 40.00, longitude: -105.00)
        ]

        #expect(vm.matches(games, within: 2).isEmpty)
    }

    // MARK: Up Next

    @Test func upNextMatch_isSoonestConfirmedGame() async {
        let me = UUID()
        let match = MockMatchService()
        let soon = Fixtures.match(startInHours: 5, confirmedUser: me)
        let later = Fixtures.match(startInHours: 30, confirmedUser: me)
        let notMine = Fixtures.match(startInHours: 1)   // no confirmed reservation for me
        match.openMatchesResult = .success([later, notMine, soon])
        let session = MockSession()
        session.userID = me
        let vm = makeVM(match: match, session: session)

        await vm.load()

        #expect(vm.upNextMatch?.id == soon.id)
    }

    // MARK: Ranking

    @Test func ranked_ordersByRelevance_nearBeatsFar() async {
        let vm = await grantedVM()
        let near = Fixtures.match(latitude: 39.51, longitude: -105.00)   // ~0.7 mi
        let far  = Fixtures.match(latitude: 39.90, longitude: -105.00)   // ~27 mi

        let ranked = vm.ranked([far, near])

        #expect(ranked.first?.id == near.id)
    }

    // MARK: Favorite toggle → records + re-ranks

    @Test func toggleFavorite_recordsAddAndReRanks() async {
        let profile = MockProfileService()
        let vm = makeVM(profile: profile)
        let favFacility = UUID()
        let favMatch = Fixtures.match(facilityId: favFacility)
        let otherMatch = Fixtures.match(facilityId: UUID())

        // Equal scores before favoriting → stable order preserves the input order.
        #expect(vm.ranked([otherMatch, favMatch]).first?.id == otherMatch.id)

        await vm.toggleFavorite(facilityId: favFacility)

        #expect(profile.addedFavorites == [favFacility])
        #expect(vm.favoriteFacilityIds.contains(favFacility))
        // The favorited facility's game now ranks ahead of the other.
        #expect(vm.ranked([otherMatch, favMatch]).first?.id == favMatch.id)
    }

    @Test func toggleFavorite_secondCallRemovesAndRecords() async {
        let profile = MockProfileService()
        let vm = makeVM(profile: profile)
        let facility = UUID()

        await vm.toggleFavorite(facilityId: facility)   // add
        await vm.toggleFavorite(facilityId: facility)   // remove

        #expect(profile.addedFavorites == [facility])
        #expect(profile.removedFavorites == [facility])
        #expect(vm.favoriteFacilityIds.contains(facility) == false)
    }

    // MARK: Leaving a paid game — refund preview precedes leave

    /// Loads a signed-in user with a single confirmed, paid reservation.
    private func paidVM(
        me: UUID,
        payments: MockPaymentService,
        match: MockMatchService
    ) async -> (GamesViewModel, Match) {
        let session = MockSession(); session.userID = me
        match.openMatchesResult = .success([Fixtures.match(confirmedUser: me, basePrice: 180)])
        let notifications = MockNotificationService()
        let vm = makeVM(match: match, session: session, notifications: notifications, payments: payments)
        await vm.load()
        return (vm, vm.matches.first!)
    }

    @Test func beginThenConfirmLeave_previewPrecedesLeave_neverPlainLeave() async {
        let me = UUID()
        let payments = MockPaymentService()
        payments.previewRefundResult = (amount: Decimal(15), tier: .full)
        payments.leaveRefund = Decimal(15)
        let match = MockMatchService()
        let (vm, game) = await paidVM(me: me, payments: payments, match: match)

        await vm.leave(game)   // routes to beginLeave for a paid reservation

        #expect(payments.previewRefundCallCount == 1)
        #expect(vm.pendingLeave?.tier == .full)
        #expect(vm.pendingLeave?.amount == Decimal(15))
        #expect(match.leaveCallCount == 0)              // never plain leave

        let refund = await vm.confirmLeave()

        #expect(refund == Decimal(15))
        #expect(payments.leavePaidMatchCallCount == 1)
        #expect(payments.callLog == ["preview", "leave"])   // preview strictly precedes leave
        #expect(match.leaveCallCount == 0)                  // still never plain leave
        #expect(vm.pendingLeave == nil)
    }

    @Test func leavePaidReservation_neverCallsPlainLeave() async {
        let me = UUID()
        let payments = MockPaymentService()
        payments.previewRefundResult = (amount: Decimal(0), tier: .none)
        let match = MockMatchService()
        let (vm, game) = await paidVM(me: me, payments: payments, match: match)

        await vm.leave(game)

        #expect(match.leaveCallCount == 0)
        #expect(payments.previewRefundCallCount == 1)
        #expect(payments.lastPreviewMatchId == game.id)
    }

    @Test func leaveHostExemption_usesPlainLeave() async {
        let me = UUID()
        let session = MockSession(); session.userID = me
        let match = MockMatchService()
        let payments = MockPaymentService()
        let hosted = Fixtures.match(confirmedUser: me, hostId: me)
        match.openMatchesResult = .success([hosted])
        let vm = makeVM(match: match, session: session, payments: payments)
        await vm.load()

        await vm.leave(vm.matches.first!)

        #expect(match.leaveCallCount == 1)
        #expect(payments.previewRefundCallCount == 0)
    }

    // MARK: Claim payment (promoted off the waitlist)

    @Test func payForClaim_success_reloadsToConfirmed() async {
        let me = UUID()
        let mid = UUID()
        let session = MockSession(); session.userID = me
        let payments = MockPaymentService()
        let match = MockMatchService()
        let vm = makeVM(match: match, session: session, payments: payments)

        // The player currently holds a promoted, unpaid spot.
        let pending = Fixtures.match(id: mid, pendingUser: me,
                                     paymentDeadline: Date().addingTimeInterval(1800), basePrice: 180)
        match.openMatchesResult = .success([pending])
        await vm.load()
        // After payment, the server-authoritative reload reports confirmation.
        match.openMatchesResult = .success([
            Fixtures.match(id: mid, confirmedUser: me, basePrice: 180)
        ])
        await vm.payForClaim(vm.matches.first!)

        #expect(payments.payForClaimCallCount == 1)
        #expect(payments.lastClaimMatchId == mid)
        #expect(vm.matches.first?.isConfirmed(by: me) == true)   // reload reflects the flip
    }

    @Test func payForClaim_userCancels_isBenign() async {
        let me = UUID()
        let session = MockSession(); session.userID = me
        let payments = MockPaymentService()
        payments.claimError = PaymentError.cancelled
        let match = MockMatchService()
        let pending = Fixtures.match(
            pendingUser: me,
            paymentDeadline: Date().addingTimeInterval(1800),
            basePrice: 180
        )
        match.openMatchesResult = .success([pending])
        let vm = makeVM(match: match, session: session, payments: payments)
        await vm.load()

        await vm.payForClaim(vm.matches.first!)

        #expect(payments.payForClaimCallCount == 0)   // threw before recording
        #expect(vm.actionError == nil)                // cancelling Apple Pay isn't an error
    }

    // MARK: Deadline + grace-window exposure

    @Test func pendingPayment_exposesClaimDeadlineAndOccupiesSeat() async {
        let me = UUID()
        let deadline = Date().addingTimeInterval(1800)
        let session = MockSession(); session.userID = me
        let match = MockMatchService()
        match.openMatchesResult = .success([
            Fixtures.match(pendingUser: me, paymentDeadline: deadline, basePrice: 180)
        ])
        let vm = makeVM(match: match, session: session)
        await vm.load()
        let game = vm.matches.first!

        #expect(vm.claimDeadline(for: game) == deadline)
        #expect(game.isPendingPayment(by: me) == true)
        #expect(game.occupiedCount == 1)          // the pending spot holds capacity
        #expect(game.joinedCount == 0)            // …but isn't a confirmed player
    }

    // MARK: Default position writes to Supabase

    @Test func quickJoin_usesSavedPositionAndNoteThroughVerifiedPaymentFlow() async {
        let game = Fixtures.match(basePrice: 180)
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let payments = MockPaymentService()
        let profile = MockProfileService()
        profile.myProfileResult = .success(
            Fixtures.profile(prefs: Fixtures.playerPrefs(
                defaultPosition: "gk",
                defaultNote: "Blue jersey"
            ))
        )
        let vm = makeVM(match: match, profile: profile, payments: payments)

        await vm.load()
        #expect(vm.quickJoinEligible(game))
        let joined = await vm.quickJoin(game)

        #expect(joined)
        #expect(!vm.quickJoinEligible(game))
        #expect(payments.payAndJoinCallCount == 1)
        #expect(payments.lastArgs?.position == "gk")
        #expect(payments.lastArgs?.note == "Blue jersey")
    }

    @Test func quickJoin_isHiddenWithoutSavedPosition() async {
        let game = Fixtures.match(basePrice: 180)
        let match = MockMatchService()
        match.openMatchesResult = .success([game])
        let profile = MockProfileService()
        profile.myProfileResult = .success(
            Fixtures.profile(prefs: Fixtures.playerPrefs(defaultPosition: nil))
        )
        let payments = MockPaymentService()
        let vm = makeVM(match: match, profile: profile, payments: payments)

        await vm.load()
        let joined = await vm.quickJoin(game)

        #expect(!vm.quickJoinEligible(game))
        #expect(!joined)
        #expect(payments.payAndJoinCallCount == 0)
    }

    @Test func rememberDefaultPosition_writesPrefs() async {
        let profile = MockProfileService()
        let vm = makeVM(profile: profile)

        await vm.rememberDefaultPosition(.goalkeeper)

        #expect(profile.updatedPrefs.count == 1)
        #expect(profile.updatedPrefs.first?.defaultPosition == .goalkeeper)
        #expect(vm.prefs.defaultPosition == .goalkeeper)
    }

    // MARK: Waitlist join does not charge until a spot is offered

    @Test func joinWhenFull_joinsWaitlistWithoutCharge_noPaymentCall() async {
        let session = MockSession()
        let matchSvc = MockMatchService()
        let payments = MockPaymentService()
        let full = Fixtures.match(confirmedCount: 12, basePrice: 180)   // cap 12 → full
        let vm = makeVM(match: matchSvc, session: session, payments: payments)
        matchSvc.openMatchesResult = .success([full])
        await vm.load()

        #expect(full.isFull == true)
        await vm.join(full, position: .midfield, note: nil)

        #expect(payments.payAndJoinCallCount == 0)   // no charge to join a waitlist
        #expect(matchSvc.joinWaitlistCallCount == 1) // server-ordered waitlist RPC
    }

    // MARK: "Changed my mind" undo visibility

    @Test func canUndoJoin_onlyInsideGraceWindowAndFarKickoff() async {
        let me = UUID()
        let now = Date()
        let session = MockSession(); session.userID = me
        let matchSvc = MockMatchService()
        let fresh = Fixtures.match(startInHours: 48, confirmedUser: me,
                                   joinedAt: now.addingTimeInterval(-120), basePrice: 180)
        matchSvc.openMatchesResult = .success([fresh])
        let vm = makeVM(match: matchSvc, session: session)
        await vm.load()

        // Confirmed, joined 2 min ago, kickoff 48h away → undo shown.
        #expect(vm.canUndoJoin(vm.matches.first!, now: now) == true)

        // Joined 20 min ago → past the 10-minute window.
        let stale = Fixtures.match(startInHours: 48, confirmedUser: me,
                                   joinedAt: now.addingTimeInterval(-1200), basePrice: 180)
        #expect(vm.canUndoJoin(stale, now: now) == false)

        // Fresh join but kickoff only 1h away → not >24h out.
        let soonKickoff = Fixtures.match(startInHours: 1, confirmedUser: me,
                                         joinedAt: now.addingTimeInterval(-60), basePrice: 180)
        #expect(vm.canUndoJoin(soonKickoff, now: now) == false)
    }

    @Test func graceWindow_activeOnlyWhenFreshAndKickoffFarOff() async {
        let me = UUID()
        let now = Date()
        let session = MockSession(); session.userID = me
        let match = MockMatchService()
        // Joined 2 min ago, kickoff 48h away.
        let fresh = Fixtures.match(startInHours: 48, confirmedUser: me,
                                   joinedAt: now.addingTimeInterval(-120), basePrice: 180)
        match.openMatchesResult = .success([fresh])
        let vm = makeVM(match: match, session: session)
        await vm.load()
        let game = vm.matches.first!

        #expect(vm.isInGraceWindow(game, now: now) == true)
        #expect(vm.joinedAt(of: game) == now.addingTimeInterval(-120))

        // Joined 20 min ago → outside the 10-minute window.
        let stale = Fixtures.match(startInHours: 48, confirmedUser: me,
                                   joinedAt: now.addingTimeInterval(-1200), basePrice: 180)
        #expect(vm.isInGraceWindow(stale, now: now) == false)
    }

    // MARK: Realtime roster-promotion diff (pure helper)

    @Test func diff_promotedToClaim() {
        let me = UUID(); let mid = UUID()
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let previous = [Fixtures.match(id: mid, waitlistUser: me)]
        let current = [Fixtures.match(id: mid, pendingUser: me, paymentDeadline: deadline)]

        #expect(RosterPromotion.events(previous: previous, current: current, userId: me)
                == [.promotedToClaim(matchId: mid, deadline: deadline)])
    }

    @Test func diff_waitlistCannotPromoteDirectlyToConfirmed() {
        let me = UUID(); let mid = UUID()
        let previous = [Fixtures.match(id: mid, waitlistUser: me)]
        let current = [Fixtures.match(id: mid, confirmedUser: me)]

        #expect(RosterPromotion.events(previous: previous, current: current, userId: me).isEmpty)
    }

    @Test func diff_claimConfirmed_isTheCelebrationEvent() {
        // pending_payment → confirmed is the only promotion that makes a spot yours.
        let me = UUID(); let mid = UUID()
        let previous = [Fixtures.match(id: mid, pendingUser: me)]
        let current = [Fixtures.match(id: mid, confirmedUser: me)]

        #expect(RosterPromotion.events(previous: previous, current: current, userId: me)
                == [.claimConfirmed(matchId: mid)])
    }

    @Test func diff_unchangedAndLeftProduceNoEvents() {
        let me = UUID(); let mid = UUID()

        // Unchanged: confirmed → confirmed.
        #expect(RosterPromotion.events(
            previous: [Fixtures.match(id: mid, confirmedUser: me)],
            current: [Fixtures.match(id: mid, confirmedUser: me)],
            userId: me).isEmpty)

        // Left: was confirmed, now no longer on the roster.
        #expect(RosterPromotion.events(
            previous: [Fixtures.match(id: mid, confirmedUser: me)],
            current: [Fixtures.match(id: mid)],
            userId: me).isEmpty)

        // Brand-new join (absent → confirmed) is not a promotion.
        #expect(RosterPromotion.events(
            previous: [Fixtures.match(id: mid)],
            current: [Fixtures.match(id: mid, confirmedUser: me)],
            userId: me).isEmpty)
    }

    // MARK: Single claim notification per promotion

    @Test func promotion_schedulesClaimNotificationExactlyOnce() async {
        let me = UUID(); let mid = UUID()
        let session = MockSession(); session.userID = me
        let matchSvc = MockMatchService()
        let notifications = MockNotificationService()

        // Prior load: the player is waitlisted (establishes the "before" snapshot).
        matchSvc.openMatchesResult = .success([Fixtures.match(id: mid, waitlistUser: me, basePrice: 180)])
        let vm = makeVM(match: matchSvc, session: session, notifications: notifications)
        await vm.load()

        // Promotion: waitlist → pending_payment → exactly one claim notification.
        matchSvc.openMatchesResult = .success([
            Fixtures.match(id: mid, pendingUser: me, paymentDeadline: Date().addingTimeInterval(600), basePrice: 180)
        ])
        await vm.load()

        let claimId = "claim-\(mid.uuidString)"
        #expect(notifications.scheduled.filter { $0.id == claimId }.count == 1)

        // A further reload while still pending must NOT re-notify.
        await vm.load()
        #expect(notifications.scheduled.filter { $0.id == claimId }.count == 1)
    }

    // MARK: Post-game prompt

    @Test func markStatsLogged_clearsPostGamePromptWithoutARefetch() async {
        let me = UUID(); let mid = UUID()
        let session = MockSession(); session.userID = me
        let matchSvc = MockMatchService()
        // A game that finished two hours ago, which the player was confirmed in.
        matchSvc.openMatchesResult = .success([Fixtures.match(id: mid, startInHours: -3.5, confirmedUser: me)])
        let vm = makeVM(match: matchSvc, session: session)
        await vm.load()

        #expect(vm.postGamePrompt?.id == mid)

        vm.markStatsLogged(mid)

        #expect(vm.loggedMatchIds.contains(mid))
        #expect(vm.postGamePrompt == nil)
    }
}
