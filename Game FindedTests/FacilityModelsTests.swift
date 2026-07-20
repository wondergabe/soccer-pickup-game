//
//  FacilityModelsTests.swift
//  Game FindedTests
//
//  Decode tests for FacilityStatus (via a Facility row). Inline JSON fixtures
//  mirror the exact snake_case shapes PostgREST returns.
//

import Testing
import Foundation
@testable import Game_Finded

struct FacilityModelsTests {

    private let decoder = JSONDecoder()

    // MARK: - FacilityStatus

    @Test func facilityStatus_decodesEachRawValue() throws {
        // Direct enum decode from the DB string values.
        #expect(try decoder.decode(FacilityStatus.self, from: Data("\"draft\"".utf8)) == .draft)
        #expect(try decoder.decode(FacilityStatus.self, from: Data("\"active\"".utf8)) == .active)
        #expect(try decoder.decode(FacilityStatus.self, from: Data("\"archived\"".utf8)) == .archived)
    }

    @Test func facility_decodesStatusFromRow() throws {
        let json = """
        {
            "id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F60",
            "name": "Castle Rock Indoor",
            "address": "1609 Park St",
            "city": "Castle Rock",
            "latitude": 39.387123,
            "longitude": -104.858712,
            "contact_phone": null,
            "photo_url": null,
            "status": "active",
            "entrance_photo_url": null,
            "gate_code": null,
            "parking_latitude": null,
            "parking_longitude": null,
            "parking_note": null
        }
        """
        let facility = try decoder.decode(Facility.self, from: Data(json.utf8))
        #expect(facility.status == .active)
        #expect(facility.name == "Castle Rock Indoor")
    }

    @Test func facility_decodesDraftStatus() throws {
        // A freshly created facility comes back as a draft.
        let json = """
        {
            "id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F61",
            "name": "New Venue",
            "address": "1 Main St",
            "city": null,
            "latitude": 40.0,
            "longitude": -105.0,
            "status": "draft"
        }
        """
        let facility = try decoder.decode(Facility.self, from: Data(json.utf8))
        #expect(facility.status == .draft)
    }
}
