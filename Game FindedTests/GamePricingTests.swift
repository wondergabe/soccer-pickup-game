//
//  GamePricingTests.swift
//  Game FindedTests
//
//  Player-price contract: the app displays immutable integer cents supplied by
//  the server and never reconstructs retail price from wholesale slot cost.
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct GamePricingTests {

    @Test func match_usesServerPriceSnapshotInsteadOfWholesaleSlotMath() throws {
        let json = """
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "slot_id": "AAAAAAAA-0000-0000-0000-000000000001",
            "host_id": "22222222-2222-2222-2222-222222222222",
            "skill_level": "all",
            "gender_mix": "coed",
            "player_cap": 14,
            "min_players": 12,
            "description": null,
            "status": "open",
            "price_per_player_cents": 1499,
            "pricing_snapshot_id": "33333333-3333-3333-3333-333333333333",
            "pricing_version": 4,
            "slot": {
                "id": "AAAAAAAA-0000-0000-0000-000000000001",
                "facility_id": "44444444-4444-4444-4444-444444444444",
                "start_time": "2026-08-01T18:00:00Z",
                "end_time": "2026-08-01T19:00:00Z",
                "field_size": "7v7",
                "base_price": 235,
                "status": "claimed"
            },
            "reservations": []
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let match = try decoder.decode(Match.self, from: Data(json.utf8))

        #expect(match.pricePerPlayerCents == 1_499)
        #expect(match.perHeadFee == Decimal(1_499) / 100)
        #expect(match.perHeadFeeText.contains("14.99"))
        #expect(match.pricingVersion == 4)
    }

    @Test func match_withoutAuthoritativePriceIsNotPayable() throws {
        let json = """
        {
            "id": "11111111-1111-1111-1111-111111111111",
            "slot_id": "AAAAAAAA-0000-0000-0000-000000000001",
            "host_id": null,
            "skill_level": "all",
            "gender_mix": "coed",
            "player_cap": 14,
            "min_players": 12,
            "description": null,
            "status": "open",
            "reservations": []
        }
        """

        let match = try JSONDecoder().decode(Match.self, from: Data(json.utf8))

        #expect(match.hasAuthoritativePrice == false)
        #expect(match.isPaid == false)
    }

    @Test func standardFormatsExposeOneComplimentaryHostSeat() {
        #expect(GameFormat.sevenVSeven.capacity == 14)
        #expect(GameFormat.sevenVSeven.minimumAttendance == 12)
        #expect(GameFormat.sevenVSeven.minimumPaidPlayers == 11)
        #expect(GameFormat.eightVEight.capacity == 16)
        #expect(GameFormat.eightVEight.minimumPaidPlayers == 13)
    }
}
