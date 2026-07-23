//
//  CardDismissTests.swift
//  Game FindedTests
//
//  Pins the feel rules behind swipe-to-dismiss on the Nearby map's preview card:
//  downward drag tracks the finger exactly, upward drag rubber-bands and stays
//  bounded, and a release dismisses on distance *or* flick — but not when the
//  finger is already heading back up.
//

import Testing
import CoreGraphics
@testable import Game_Finded

struct CardDismissTests {

    // MARK: - Downward tracking

    @Test func downwardDragTracksTheFingerOneToOne() {
        #expect(CardDismiss.offset(for: 0) == 0)
        #expect(CardDismiss.offset(for: 40) == 40)
        #expect(CardDismiss.offset(for: 250) == 250)
    }

    // MARK: - Upward rubber-banding

    @Test func upwardDragResistsInsteadOfTracking() {
        let pulled = CardDismiss.offset(for: -40)
        #expect(pulled < 0)                 // still moves — not nailed down
        #expect(pulled > -40)               // but less than the finger travelled
    }

    @Test func upwardDragNeverPassesTheLimit() {
        // Absurd pull: the curve is asymptotic, so it approaches but never reaches.
        let yanked = CardDismiss.offset(for: -100_000)
        #expect(yanked > -CardDismiss.upwardLimit)
        #expect(yanked < -CardDismiss.upwardLimit * 0.9)
    }

    @Test func upwardResistanceStiffensWithDistance() {
        // Each further 40pt of pull buys less travel than the 40pt before it.
        let first = -CardDismiss.offset(for: -40)
        let second = -CardDismiss.offset(for: -80) - first
        let third = -CardDismiss.offset(for: -120) - first - second
        #expect(second < first)
        #expect(third < second)
    }

    // MARK: - Fade

    @Test func opacityHoldsAtRestAndFadesTowardTheThreshold() {
        #expect(CardDismiss.opacity(for: 0) == 1)
        #expect(CardDismiss.opacity(for: CardDismiss.dismissDistance)
                == 1 - CardDismiss.fadeAtThreshold)
    }

    @Test func opacityDoesNotKeepFadingPastTheThreshold() {
        #expect(CardDismiss.opacity(for: 400) == 1 - CardDismiss.fadeAtThreshold)
    }

    @Test func upwardDragDoesNotFadeTheCard() {
        #expect(CardDismiss.opacity(for: -60) == 1)
    }

    // MARK: - Release

    @Test func slowShortDragSnapsBack() {
        #expect(CardDismiss.shouldDismiss(translation: 30, velocity: 0) == false)
    }

    @Test func slowLongDragDismisses() {
        #expect(CardDismiss.shouldDismiss(translation: 140, velocity: 0) == true)
    }

    @Test func shortFastFlickDismisses() {
        // 30pt travelled, but moving 900pt/s — clearly a throw-away, not a nudge.
        #expect(CardDismiss.shouldDismiss(translation: 30, velocity: 900) == true)
    }

    @Test func dragPulledBackUpOnReleaseStaysPut() {
        // Past the raw distance, but the finger reversed — the player changed
        // their mind, so the card should settle rather than vanish.
        #expect(CardDismiss.shouldDismiss(translation: 100, velocity: -800) == false)
    }

    @Test func upwardDragNeverDismisses() {
        #expect(CardDismiss.shouldDismiss(translation: -120, velocity: -400) == false)
        #expect(CardDismiss.shouldDismiss(translation: -120, velocity: 0) == false)
    }
}
