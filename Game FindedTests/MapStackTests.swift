//
//  MapStackTests.swift
//  Game FindedTests
//
//  Unit tests for the pure same-venue detection that drives the map's pick-a-time
//  list vs. zoom-to-fit decision.
//

import Testing
import CoreLocation
@testable import Game_Finded

struct MapStackTests {

    private func coord(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    @Test func singleGame_isNeverAStack() {
        #expect(MapStack.isSingleLocation([coord(39.37, -104.85)]) == false)
        #expect(MapStack.isSingleLocation([]) == false)
    }

    @Test func identicalCoordinates_areOneLocation() {
        let same = [coord(39.37, -104.85), coord(39.37, -104.85), coord(39.37, -104.85)]
        #expect(MapStack.isSingleLocation(same) == true)
    }

    @Test func withinThreshold_isOneLocation() {
        // ~40m apart in each axis — still the same venue.
        let close = [coord(39.3700, -104.8500), coord(39.3703, -104.8503)]
        #expect(MapStack.isSingleLocation(close) == true)
    }

    @Test func distinctFacilities_areNotOneLocation() {
        // Miles apart — genuine multi-facility cluster; zoom-to-fit should handle it.
        let far = [coord(39.37, -104.85), coord(39.55, -104.79)]
        #expect(MapStack.isSingleLocation(far) == false)
    }

    @Test func spreadOnlyInLongitude_isNotOneLocation() {
        let lonSpread = [coord(39.37, -104.8500), coord(39.37, -104.8600)]
        #expect(MapStack.isSingleLocation(lonSpread) == false)
    }
}
