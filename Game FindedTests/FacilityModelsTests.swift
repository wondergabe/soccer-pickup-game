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

    // MARK: - Reporting RPC row shapes

    @Test func facilityDashboard_decodesRPCRow() throws {
        // Exactly what facility_dashboard(...) returns: snake_case, numeric fill rate.
        let json = """
        {
            "upcoming_open_slots": 8,
            "claimed_matches_upcoming": 5,
            "confirmed_players_7d": 42,
            "fill_rate_7d": 0.8125
        }
        """
        let dash = try decoder.decode(FacilityDashboard.self, from: Data(json.utf8))
        #expect(dash.upcomingOpenSlots == 8)
        #expect(dash.claimedMatchesUpcoming == 5)
        #expect(dash.confirmedPlayers7d == 42)
        #expect(dash.fillRatePercent == 81)   // 0.8125 → 81%
    }

    @Test func facilityEarnings_decodesRPCRow() throws {
        // facility_earnings_summary(...) — bigint cents + a timestamptz period_start.
        let dateDecoder = JSONDecoder()
        dateDecoder.dateDecodingStrategy = .iso8601
        let json = """
        {
            "period_start": "2026-06-20T00:00:00Z",
            "gross_cents": 120000,
            "refunded_cents": 5000,
            "games_run": 9,
            "players_served": 61,
            "recovered_offpeak_cents": 30000,
            "unsold_cents": 18000
        }
        """
        let earnings = try dateDecoder.decode(FacilityEarnings.self, from: Data(json.utf8))
        #expect(earnings.grossCents == 120000)
        #expect(earnings.unsoldCents == 18000)
        #expect(earnings.playersServed == 61)
    }

    @Test func utilizationBucket_decodesRPCRow() throws {
        // facility_utilization(...) — a dead hour: slots offered, none claimed.
        let json = """
        {
            "field_id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F60",
            "field_name": "Pod 1",
            "dow": 2,
            "hour_start": 20,
            "slot_count": 4,
            "claimed_count": 0,
            "filled_count": 0,
            "sellout_count": 0,
            "gross_cents": 0,
            "unsold_cents": 72000
        }
        """
        let bucket = try decoder.decode(FacilityUtilizationBucket.self, from: Data(json.utf8))
        #expect(bucket.fieldName == "Pod 1")
        #expect(bucket.hourStart == 20)
        #expect(bucket.isDeadHour == true)
        #expect(bucket.unsoldCents == 72000)
    }
}
