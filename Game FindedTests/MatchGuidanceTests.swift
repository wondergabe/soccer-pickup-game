//
//  MatchGuidanceTests.swift
//  Game FindedTests
//
//  Unit tests for the pure detail-page guidance logic: the what-to-bring
//  checklist, the refund/cancellation timeline, and roster tenure.
//

import Testing
import Foundation
@testable import Game_Finded

struct MatchGuidanceTests {

    // MARK: - What to bring

    @Test func whatToBring_includesCoreIndoorItems() {
        let items = WhatToBring.items(for: Fixtures.match())
        let titles = items.map(\.title)
        #expect(titles.contains("Shin guards"))
        // No surface on the fixture → the safe turf default.
        #expect(titles.contains("Turf shoes or flats"))
        #expect(titles.contains("Water bottle"))
        // The "no fountains" nudge is the whole point of surfacing water.
        #expect(items.contains { $0.title == "Water bottle" && $0.subtitle == "No fountains on site" })
    }

    @Test func whatToBring_itemsHaveStableUniqueIds() {
        let items = WhatToBring.items(for: Fixtures.match())
        let ids = Set(items.map(\.id))
        #expect(ids.count == items.count)   // ids (systemImage) are unique
    }

    // MARK: - Surface-specific footwear

    private func footwearTitle(surface: String?) -> String? {
        WhatToBring.items(for: Fixtures.match(surface: surface))
            .first { $0.systemImage == "shoe.2" }?.title
    }

    @Test func whatToBring_footwearMatchesSurface() {
        #expect(footwearTitle(surface: "turf") == "Turf shoes or flats")
        #expect(footwearTitle(surface: "Turf") == "Turf shoes or flats")            // casing-insensitive
        #expect(footwearTitle(surface: "Artificial Grass") == "Turf shoes or flats") // artificial beats "grass"
        #expect(footwearTitle(surface: "Natural Grass") == "Firm-ground cleats")
        #expect(footwearTitle(surface: "Indoor Court") == "Flat court shoes")
        #expect(footwearTitle(surface: "Futsal") == "Flat court shoes")
        #expect(footwearTitle(surface: nil) == "Turf shoes or flats")               // unknown → safe default
    }

    private func titles(surface: String?) -> [String] {
        WhatToBring.items(for: Fixtures.match(surface: surface)).map(\.title)
    }

    @Test func whatToBring_includesSurfaceExtras() {
        // Grass game → the outdoor weather heads-up rides alongside the cleats.
        let grass = titles(surface: "Natural Grass")
        #expect(grass.contains("Firm-ground cleats"))
        #expect(grass.contains("Dress for the weather"))

        // Court game → the futsal-ball heads-up.
        #expect(titles(surface: "Futsal").contains("Expect a futsal ball"))

        // Turf (and the default) → the turf-burn long-socks tip.
        #expect(titles(surface: "turf").contains("Long socks or leggings"))
        #expect(titles(surface: nil).contains("Long socks or leggings"))
    }

    @Test func whatToBring_surfaceExtrasDontLeakAcrossSurfaces() {
        // A grass game shouldn't tell you to expect a futsal ball, and vice versa.
        #expect(!titles(surface: "Natural Grass").contains("Expect a futsal ball"))
        #expect(!titles(surface: "Futsal").contains("Dress for the weather"))
        // Every game keeps its ids unique even with the extra row.
        let items = WhatToBring.items(for: Fixtures.match(surface: "Futsal"))
        #expect(Set(items.map(\.id)).count == items.count)
    }

    // MARK: - Refund policy

    private static let kickoff = Date(timeIntervalSince1970: 1_700_000_000)

    private func policy() -> RefundPolicy { RefundPolicy(kickoff: Self.kickoff) }

    @Test func refund_cutoffsDerivedFromKickoff() {
        let p = policy()
        #expect(p.fullUntil == Self.kickoff.addingTimeInterval(-24 * 3600))
        #expect(p.halfUntil == Self.kickoff.addingTimeInterval(-2 * 3600))
    }

    @Test func refund_fullTierWellBeforeCutoff() {
        let p = policy()
        #expect(p.current(now: Self.kickoff.addingTimeInterval(-48 * 3600)) == .full)
        #expect(p.current(now: p.fullUntil.addingTimeInterval(-1)) == .full)
    }

    @Test func refund_boundariesFlipOnExactCutoff() {
        let p = policy()
        // Exactly at a cutoff you're already in the next, less-generous tier.
        #expect(p.current(now: p.fullUntil) == .half)
        #expect(p.current(now: p.halfUntil.addingTimeInterval(-1)) == .half)
        #expect(p.current(now: p.halfUntil) == .none)
    }

    @Test func refund_noneTierAtAndAfterKickoff() {
        let p = policy()
        #expect(p.current(now: Self.kickoff) == .none)
        #expect(p.current(now: Self.kickoff.addingTimeInterval(3600)) == .none)
    }

    @Test func refund_playerFacingLabels() {
        // Drives the pre-join cost cue on the card + detail page.
        #expect(RefundPolicy.Tier.full.refundLabel == "Full refund")
        #expect(RefundPolicy.Tier.half.refundLabel == "50% refund")
        #expect(RefundPolicy.Tier.none.refundLabel == "No refund")
    }

    // MARK: - Tenure

    @Test func tenure_newcomerForNilOrZero() {
        #expect(Tenure.isNewcomer(nil))
        #expect(Tenure.isNewcomer(0))
        #expect(!Tenure.isNewcomer(1))
        #expect(Tenure.badge(gamesPlayed: nil) == "New — say hi")
        #expect(Tenure.badge(gamesPlayed: 0) == "New — say hi")
    }

    @Test func tenure_pluralization() {
        #expect(Tenure.badge(gamesPlayed: 1) == "1 game played")
        #expect(Tenure.badge(gamesPlayed: 120) == "120 games played")
    }
}
