//
//  FieldSurfaceTests.swift
//  Game FindedTests
//
//  Unit tests for the pure surface categorizer that tailors footwear guidance to
//  the field a game is played on. Operators type surface free-text in the portal,
//  so the mapping is keyword-driven and casing-insensitive, with a safe default.
//

import Testing
@testable import Game_Finded

struct FieldSurfaceTests {

    @Test func turf_fromArtificialAndTurfPhrasings() {
        #expect(FieldSurface(raw: "turf") == .turf)
        #expect(FieldSurface(raw: "Turf") == .turf)                 // casing
        #expect(FieldSurface(raw: "Indoor Turf") == .turf)
        #expect(FieldSurface(raw: "Artificial Grass") == .turf)     // "artificial" beats "grass"
        #expect(FieldSurface(raw: "3G astro") == .turf)
    }

    @Test func naturalGrass_onlyWhenNotArtificial() {
        #expect(FieldSurface(raw: "grass") == .naturalGrass)
        #expect(FieldSurface(raw: "Natural Grass") == .naturalGrass)
    }

    @Test func court_fromIndoorHardSurfaces() {
        #expect(FieldSurface(raw: "futsal") == .court)
        #expect(FieldSurface(raw: "Indoor Court") == .court)
        #expect(FieldSurface(raw: "Hardwood") == .court)
        #expect(FieldSurface(raw: "Sport Court") == .court)
    }

    @Test func unknownOrMissing_defaultsToTurf() {
        #expect(FieldSurface(raw: nil) == .turf)
        #expect(FieldSurface(raw: "") == .turf)
        #expect(FieldSurface(raw: "moon dust") == .turf)
    }

    @Test func footwear_isDistinctPerSurface() {
        #expect(FieldSurface.turf.footwear.title == "Turf shoes or flats")
        #expect(FieldSurface.naturalGrass.footwear.title == "Firm-ground cleats")
        #expect(FieldSurface.court.footwear.title == "Flat court shoes")
        // All share the shoe glyph, keeping the checklist id stable.
        #expect(FieldSurface.turf.footwear.systemImage == "shoe.2")
        #expect(FieldSurface.naturalGrass.footwear.systemImage == "shoe.2")
        #expect(FieldSurface.court.footwear.systemImage == "shoe.2")
    }

    @Test func extras_areSurfaceSpecific() {
        #expect(FieldSurface.turf.extras.map(\.title) == ["Long socks or leggings"])
        #expect(FieldSurface.naturalGrass.extras.map(\.title) == ["Dress for the weather"])
        #expect(FieldSurface.court.extras.map(\.title) == ["Expect a futsal ball"])
    }

    @Test func extras_useIconsDistinctFromFootwear() {
        for surface in [FieldSurface.turf, .naturalGrass, .court] {
            for extra in surface.extras {
                #expect(extra.systemImage != surface.footwear.systemImage)
            }
        }
    }
}
