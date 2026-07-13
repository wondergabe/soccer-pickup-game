//
//  GamesViewModelTests.swift
//  Game FindedTests
//
//  Exercises the core Games view model against mocks — load, and the reminder /
//  calendar behavior added with the reminders feature.
//

import Testing
import Foundation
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
        calendar: MockCalendarService? = nil
    ) -> GamesViewModel {
        GamesViewModel(
            matchService: match ?? MockMatchService(),
            slotService: slot ?? MockSlotService(),
            profileService: profile ?? MockProfileService(),
            statsService: stats ?? MockStatsService(),
            session: session ?? MockSession(),
            notifications: notifications ?? MockNotificationService(),
            calendar: calendar ?? MockCalendarService()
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

    // MARK: Join → schedule reminder

    @Test func join_futureGame_schedulesReminderAndJoins() async {
        let match = MockMatchService()
        let notifications = MockNotificationService()
        let game = Fixtures.match(startInHours: 24)
        let vm = makeVM(match: match, notifications: notifications)

        await vm.join(game, position: "cm", note: nil)

        #expect(match.joinCallCount == 1)
        #expect(notifications.scheduled.contains { $0.id == game.id.uuidString })
    }

    @Test func join_gameSoonerThanTwoHours_skipsReminder() async {
        let notifications = MockNotificationService()
        let game = Fixtures.match(startInHours: 1)   // remind-at is in the past
        let vm = makeVM(notifications: notifications)

        await vm.join(game, position: "cm", note: nil)

        #expect(notifications.scheduled.isEmpty)
    }

    @Test func join_failure_setsErrorAndDoesNotSchedule() async {
        let match = MockMatchService()
        match.mutationError = TestError.notStubbed
        let notifications = MockNotificationService()
        let vm = makeVM(match: match, notifications: notifications)

        await vm.join(Fixtures.match(), position: "cm", note: nil)

        #expect(match.joinCallCount == 0)
        #expect(notifications.scheduled.isEmpty)
        #expect(vm.actionError != nil)
    }

    // MARK: Leave / cancel → cancel reminder

    @Test func leave_cancelsReminder() async {
        let notifications = MockNotificationService()
        let game = Fixtures.match()
        let vm = makeVM(notifications: notifications)

        await vm.leave(game)

        #expect(notifications.cancelledIds.contains(game.id.uuidString))
    }

    @Test func cancelMatch_cancelsReminderAndReturnsTrue() async {
        let notifications = MockNotificationService()
        let game = Fixtures.match()
        let vm = makeVM(notifications: notifications)

        let ok = await vm.cancelMatch(game)

        #expect(ok == true)
        #expect(notifications.cancelledIds.contains(game.id.uuidString))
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
}
