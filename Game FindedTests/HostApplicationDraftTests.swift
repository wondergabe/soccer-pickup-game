//
//  HostApplicationDraftTests.swift
//  Game FindedTests
//
//  Validation matrix for the pure host-application draft: a fully-valid draft is
//  complete, and flipping any one requirement off makes it incomplete with a
//  pointed hint. Also covers normalization used to build the insert payload.
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct HostApplicationDraftTests {

    // MARK: Complete

    @Test func fullDraft_isComplete() {
        let draft = Fixtures.hostDraft()
        #expect(draft.isComplete == true)
        #expect(draft.validationMessage == nil)
    }

    // MARK: Each requirement gates submission

    @Test func missingPhone_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.phone = ""
        #expect(draft.isComplete == false)
        #expect(draft.validationMessage?.contains("phone") == true)
    }

    @Test func tooFewPhoneDigits_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.phone = "123"
        #expect(draft.isComplete == false)
    }

    @Test func missingLocation_isIncomplete() {
        var draft = Fixtures.hostDraft()
        draft.city = ""
        draft.postalCode = ""
        #expect(draft.isComplete == false)
        #expect(draft.hasLocation == false)
    }

    @Test func cityOnly_satisfiesLocation() {
        var draft = Fixtures.hostDraft()
        draft.postalCode = ""
        #expect(draft.hasLocation == true)
        #expect(draft.isComplete == true)
    }

    @Test func zipOnly_satisfiesLocation() {
        var draft = Fixtures.hostDraft()
        draft.city = ""
        #expect(draft.hasLocation == true)
        #expect(draft.isComplete == true)
    }

    @Test func shortPitch_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.pitch = "Too short"
        #expect(draft.isComplete == false)
    }

    @Test func noFrequency_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.frequency = nil
        #expect(draft.isComplete == false)
    }

    @Test func notAdult_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.isAdult = false
        #expect(draft.isComplete == false)
        #expect(draft.validationMessage?.contains("18") == true)
    }

    @Test func conductNotAgreed_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.agreedConduct = false
        #expect(draft.isComplete == false)
    }

    @Test func liabilityNotAccepted_isIncomplete() {
        var draft = Fixtures.hostDraft(); draft.agreedLiability = false
        #expect(draft.isComplete == false)
    }

    // MARK: Normalization

    @Test func whitespaceOnlyValues_treatedAsEmpty() {
        var draft = Fixtures.hostDraft()
        draft.city = "   "
        draft.postalCode = "\n"
        #expect(draft.hasLocation == false)
        #expect(draft.isComplete == false)
    }

    @Test func trimsPitchForSubmission() {
        var draft = Fixtures.hostDraft()
        draft.pitch = "  I've hosted weekly games for years.  "
        #expect(draft.trimmedPitch == "I've hosted weekly games for years.")
    }

    // MARK: Progress

    @Test func emptyDraft_hasZeroProgress() {
        let draft = HostApplicationDraft()
        #expect(draft.completedCount == 0)
        #expect(draft.progress == 0)
    }

    @Test func fullDraft_isFullProgress() {
        let draft = Fixtures.hostDraft()
        #expect(draft.completedCount == draft.requirements.count)
        #expect(draft.progress == 1.0)
    }

    @Test func droppingOneRequirement_lowersProgressByOne() {
        var draft = Fixtures.hostDraft(); draft.agreedLiability = false
        #expect(draft.completedCount == draft.requirements.count - 1)
        #expect(draft.progress < 1.0)
    }

    // MARK: Frequency mapping

    @Test func frequencyRawValues_areStable() {
        #expect(HostingFrequency.weekly.rawValue == "weekly")
        #expect(HostingFrequency.multipleWeekly.rawValue == "multiple_weekly")
        #expect(HostingFrequency.multipleMonthly.rawValue == "multiple_monthly")
        #expect(HostingFrequency.occasionally.rawValue == "occasionally")
    }
}
