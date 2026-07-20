//
//  RebookSuggestionTests.swift
//  Game FindedTests
//
//  Unit tests for the pure "same time next week?" finder. Candidate start times are
//  built as 7-day multiples off the finished game, so weekday + clock time line up
//  regardless of the real "now".
//

import Testing
import Foundation
@testable import Game_Finded

struct RebookSuggestionTests {

    private let facility = UUID()
    // Finished game: 2 days ago at this facility/time/size.
    private func finished() -> Match {
        Fixtures.match(startInHours: -48, facilityId: facility, fieldSize: "6v6")
    }
    private let week = 24.0 * 7   // hours in a week

    @Test func findsSameTimeNextWeek() {
        let f = finished()
        // +7 days from the finished start → same weekday + clock time.
        let next = Fixtures.match(startInHours: -48 + week, facilityId: facility, fieldSize: "6v6")
        #expect(RebookSuggestion.nextWeek(after: f, in: [next])?.id == next.id)
    }

    @Test func picksSoonestMatch() {
        let f = finished()
        let inTwoWeeks = Fixtures.match(startInHours: -48 + 2 * week, facilityId: facility, fieldSize: "6v6")
        let nextWeek = Fixtures.match(startInHours: -48 + week, facilityId: facility, fieldSize: "6v6")
        let result = RebookSuggestion.nextWeek(after: f, in: [inTwoWeeks, nextWeek])
        #expect(result?.id == nextWeek.id)
    }

    @Test func excludesDifferentWeekday() {
        let f = finished()
        // +8 days → wrong weekday.
        let off = Fixtures.match(startInHours: -48 + week + 24, facilityId: facility, fieldSize: "6v6")
        #expect(RebookSuggestion.nextWeek(after: f, in: [off]) == nil)
    }

    @Test func excludesDifferentTimeOfDay() {
        let f = finished()
        // +7 days + 1 hour → wrong clock time.
        let off = Fixtures.match(startInHours: -48 + week + 1, facilityId: facility, fieldSize: "6v6")
        #expect(RebookSuggestion.nextWeek(after: f, in: [off]) == nil)
    }

    @Test func excludesDifferentFacilityOrSize() {
        let f = finished()
        let otherFacility = Fixtures.match(startInHours: -48 + week, facilityId: UUID(), fieldSize: "6v6")
        let otherSize = Fixtures.match(startInHours: -48 + week, facilityId: facility, fieldSize: "7v7")
        #expect(RebookSuggestion.nextWeek(after: f, in: [otherFacility, otherSize]) == nil)
    }

    @Test func excludesPastCancelledAndSelf() {
        let f = finished()
        let past = Fixtures.match(startInHours: -48 - week, facilityId: facility, fieldSize: "6v6")   // last week
        let cancelled = Fixtures.match(startInHours: -48 + week, facilityId: facility, fieldSize: "6v6", status: "cancelled")
        #expect(RebookSuggestion.nextWeek(after: f, in: [past, cancelled]) == nil)
        // The finished game itself must never be suggested.
        #expect(RebookSuggestion.nextWeek(after: f, in: [f]) == nil)
    }

    @Test func nilWhenNoCandidates() {
        #expect(RebookSuggestion.nextWeek(after: finished(), in: []) == nil)
    }
}
