//
//  ReviewPromptTests.swift
//  Game FindedTests
//
//  The one-time App Store rating ask: the pure eligibility policy, plus the
//  GamesViewModel trigger that fires it after the player's second completed
//  game — and never on a fresh install.
//

import Testing
import Foundation
@testable import Game_Finded

// MARK: - ReviewPromptPolicy (pure)

struct ReviewPromptPolicyTests {

    @Test func zeroGames_firstLaunch_isNotEligible() {
        #expect(!ReviewPromptPolicy.shouldRequest(gamesPlayed: 0, hasAlreadyRequested: false))
    }

    @Test func oneCompletedGame_isNotEligible() {
        #expect(!ReviewPromptPolicy.shouldRequest(gamesPlayed: 1, hasAlreadyRequested: false))
    }

    @Test func secondCompletedGame_isEligible() {
        #expect(ReviewPromptPolicy.shouldRequest(gamesPlayed: 2, hasAlreadyRequested: false))
    }

    @Test func beyondTwoGames_staysEligibleUntilAsked() {
        #expect(ReviewPromptPolicy.shouldRequest(gamesPlayed: 7, hasAlreadyRequested: false))
    }

    @Test func alreadyAsked_isNeverEligibleAgain() {
        #expect(!ReviewPromptPolicy.shouldRequest(gamesPlayed: 2, hasAlreadyRequested: true))
        #expect(!ReviewPromptPolicy.shouldRequest(gamesPlayed: 40, hasAlreadyRequested: true))
    }
}

// MARK: - GamesViewModel trigger

@MainActor
struct GamesViewModelReviewPromptTests {

    /// A VM whose profile fetch reports the given tenure count.
    private func makeVM(gamesPlayed: Int?, reviewPrompt: MockReviewPromptService) -> GamesViewModel {
        let profile = MockProfileService()
        profile.myProfileResult = .success(Fixtures.profile(gamesPlayed: gamesPlayed))
        return GamesViewModel(
            matchService: MockMatchService(),
            slotService: MockSlotService(),
            profileService: profile,
            statsService: MockStatsService(),
            session: MockSession(),
            notifications: MockNotificationService(),
            calendar: MockCalendarService(),
            location: MockLocationService(),
            payments: MockPaymentService(),
            reviewPrompt: reviewPrompt
        )
    }

    @Test func load_afterSecondCompletedGame_requestsReview() async {
        let review = MockReviewPromptService()
        let vm = makeVM(gamesPlayed: 2, reviewPrompt: review)

        await vm.load()

        #expect(review.requestReviewCallCount == 1)
    }

    @Test func load_afterFirstCompletedGame_doesNotRequest() async {
        let review = MockReviewPromptService()
        let vm = makeVM(gamesPlayed: 1, reviewPrompt: review)

        await vm.load()

        #expect(review.requestReviewCallCount == 0)
    }

    @Test func load_brandNewPlayer_doesNotRequest() async {
        let review = MockReviewPromptService()
        let vm = makeVM(gamesPlayed: nil, reviewPrompt: review)   // no tenure yet

        await vm.load()

        #expect(review.requestReviewCallCount == 0)
    }

    @Test func load_alreadyAskedOnThisDevice_doesNotAskAgain() async {
        let review = MockReviewPromptService()
        review.hasRequestedReview = true
        let vm = makeVM(gamesPlayed: 5, reviewPrompt: review)

        await vm.load()

        #expect(review.requestReviewCallCount == 0)
    }

    @Test func load_repeatedRefreshes_askExactlyOnce() async {
        let review = MockReviewPromptService()
        let vm = makeVM(gamesPlayed: 3, reviewPrompt: review)

        await vm.load()
        await vm.load()

        #expect(review.requestReviewCallCount == 1)
    }
}
