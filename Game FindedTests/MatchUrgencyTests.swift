//
//  MatchUrgencyTests.swift
//  Game FindedTests
//
//  Unit tests for the pure feed-card urgency read: the right signal wins in
//  priority order, pending-payment holds count against capacity, and the copy
//  pluralizes.
//

import Testing
import Foundation
@testable import Game_Finded

struct MatchUrgencyTests {

    /// Builds a bare match with an exact roster of confirmed + pending-payment seats.
    private func match(cap: Int, min: Int = 0, confirmed: Int = 0, pending: Int = 0) -> Match {
        var roster: [RosterEntry] = []
        for _ in 0..<confirmed {
            roster.append(RosterEntry(playerId: UUID(), status: "confirmed",
                                      createdAt: Date(), position: nil, note: nil, paymentDeadline: nil))
        }
        for _ in 0..<pending {
            roster.append(RosterEntry(playerId: UUID(), status: "pending_payment",
                                      createdAt: Date(), position: nil, note: nil, paymentDeadline: nil))
        }
        let slot = Slot(id: UUID(), facilityId: UUID(), startTime: Date().addingTimeInterval(3600),
                        endTime: Date().addingTimeInterval(9000), fieldSize: "6v6",
                        basePrice: 0, status: "open", facility: nil)
        return Match(id: UUID(), slotId: slot.id, hostId: UUID(), skillLevel: "all", genderMix: "coed",
                     playerCap: cap, minPlayers: min, description: nil, status: "open",
                     slot: slot, reservations: roster)
    }

    @Test func full_whenEverySeatTaken() {
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 10)) == .full)
        // Pending-payment holds still count as occupied.
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 8, pending: 2)) == .full)
    }

    @Test func lastSpot_beatsEverythingButFull() {
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 9)) == .lastSpot)
        // Even a game still short of its minimum shows the last-spot urgency.
        #expect(MatchUrgency.evaluate(match(cap: 10, min: 12, confirmed: 9)) == .lastSpot)
    }

    @Test func needsPlayers_whenBelowMinimum_beatsAlmostFull() {
        // 4 spots left, but 2 short of the minimum to run → the min signal wins.
        #expect(MatchUrgency.evaluate(match(cap: 10, min: 8, confirmed: 6)) == .needsPlayers(remaining: 2))
    }

    @Test func almostFull_withThreeOrFewerLeft() {
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 7)) == .almostFull(spotsLeft: 3))
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 8)) == .almostFull(spotsLeft: 2))
    }

    @Test func fillingFast_pastSixtyPercent_whileStillRoomy() {
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 6)) == .fillingFast)
    }

    @Test func roomy_withPlentyOfSpace() {
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 2)) == .roomy(spotsLeft: 8))
        #expect(MatchUrgency.evaluate(match(cap: 10, confirmed: 0)) == .roomy(spotsLeft: 10))
    }

    @Test func labels_readWarmlyAndPluralize() {
        #expect(MatchUrgency.full.label == "Full · waitlist open")
        #expect(MatchUrgency.lastSpot.label == "Last spot!")
        #expect(MatchUrgency.almostFull(spotsLeft: 2).label == "Only 2 spots left")
        #expect(MatchUrgency.needsPlayers(remaining: 1).label == "1 more to lock it in")
        #expect(MatchUrgency.needsPlayers(remaining: 3).label == "3 more to lock it in")
        #expect(MatchUrgency.fillingFast.label == "Filling fast")
        #expect(MatchUrgency.roomy(spotsLeft: 5).label == "5 spots open")
    }

    @Test func levels_mapToCriticalNoticeCalm() {
        #expect(MatchUrgency.lastSpot.level == .critical)
        #expect(MatchUrgency.almostFull(spotsLeft: 2).level == .critical)
        #expect(MatchUrgency.full.level == .notice)
        #expect(MatchUrgency.needsPlayers(remaining: 2).level == .notice)
        #expect(MatchUrgency.fillingFast.level == .notice)
        #expect(MatchUrgency.roomy(spotsLeft: 5).level == .calm)
    }
}
