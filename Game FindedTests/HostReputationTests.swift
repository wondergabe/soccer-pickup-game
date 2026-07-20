//
//  HostReputationTests.swift
//  Game FindedTests
//
//  Unit tests for the pure host trust-badge logic.
//

import Testing
import Foundation
@testable import Game_Finded

struct HostReputationTests {

    private func summary(hosted: Int?, rating: Double?, count: Int) -> String {
        HostReputation.summary(hostedGames: hosted, rating: rating, ratingCount: count)
    }

    @Test func newHost_whenNothingToShow() {
        #expect(summary(hosted: nil, rating: nil, count: 0) == "New host")
        #expect(summary(hosted: 0, rating: nil, count: 0) == "New host")
        // A rating with zero count is not shown (shouldn't happen, but guard it).
        #expect(summary(hosted: 0, rating: 4.9, count: 0) == "New host")
    }

    @Test func ratingOnly() {
        #expect(summary(hosted: 0, rating: 4.8, count: 12) == "4.8★ (12)")
        #expect(summary(hosted: nil, rating: 5.0, count: 1) == "5.0★ (1)")
    }

    @Test func hostedOnly_withPluralization() {
        #expect(summary(hosted: 1, rating: nil, count: 0) == "Hosted 1 game")
        #expect(summary(hosted: 20, rating: nil, count: 0) == "Hosted 20 games")
    }

    @Test func bothExperienceAndRating_orderedExperienceFirst() {
        #expect(summary(hosted: 20, rating: 4.8, count: 12) == "Hosted 20 games · 4.8★ (12)")
    }

    @Test func ratingRoundsToOneDecimal() {
        #expect(HostReputation.formatRating(4.75) == "4.8")
        #expect(HostReputation.formatRating(4.24) == "4.2")
        #expect(HostReputation.formatRating(5) == "5.0")
    }

    @Test func badges_tagRatingDistinctly() {
        let badges = HostReputation.badges(hostedGames: 20, rating: 4.8, ratingCount: 12)
        #expect(badges.count == 2)
        #expect(badges.first?.isRating == false)   // "Hosted 20 games"
        #expect(badges.last?.isRating == true)     // rating badge
    }
}
