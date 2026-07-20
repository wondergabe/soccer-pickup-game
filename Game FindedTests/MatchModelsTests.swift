//
//  MatchModelsTests.swift
//  Game FindedTests
//
//  Decode tests for Match, focused on the nullable `host_id` contract. Platform/ops-
//  authored ("hostless") games carry host_id = null; the shipped feed decodes the
//  whole result as [Match] in one shot, so a single null-host row must NOT break the
//  decode. Inline JSON fixtures mirror the exact snake_case shape PostgREST returns.
//

import Testing
import Foundation
@testable import Game_Finded

struct MatchModelsTests {

    private let decoder = JSONDecoder()

    /// A minimal matches row. `hostId` is interpolated verbatim so we can pass a
    /// quoted UUID or the literal `null`.
    private func matchJSON(id: String, hostId: String) -> String {
        """
        {
            "id": "\(id)",
            "slot_id": "AAAAAAAA-0000-0000-0000-000000000001",
            "host_id": \(hostId),
            "skill_level": "all",
            "gender_mix": "coed",
            "player_cap": 10,
            "min_players": 0,
            "description": null,
            "status": "open",
            "reservations": []
        }
        """
    }

    @Test func match_decodesNullHostIdAsNil() throws {
        let json = matchJSON(id: "11111111-1111-1111-1111-111111111111", hostId: "null")
        let match = try decoder.decode(Match.self, from: Data(json.utf8))
        #expect(match.hostId == nil)
    }

    @Test func match_decodesPresentHostId() throws {
        let host = "22222222-2222-2222-2222-222222222222"
        let json = matchJSON(id: "11111111-1111-1111-1111-111111111111", hostId: "\"\(host)\"")
        let match = try decoder.decode(Match.self, from: Data(json.utf8))
        #expect(match.hostId == UUID(uuidString: host))
    }

    /// The feed-safety guarantee: fetchOpenMatches decodes the entire result as one
    /// [Match]. A hostless row alongside a hosted one must not throw.
    @Test func matchArray_decodesWithMixedHostPresence() throws {
        let json = """
        [
            \(matchJSON(id: "11111111-1111-1111-1111-111111111111", hostId: "null")),
            \(matchJSON(id: "33333333-3333-3333-3333-333333333333", hostId: "\"22222222-2222-2222-2222-222222222222\""))
        ]
        """
        let matches = try decoder.decode([Match].self, from: Data(json.utf8))
        #expect(matches.count == 2)
        #expect(matches[0].hostId == nil)
        #expect(matches[1].hostId != nil)
    }

    @Test func isHosted_isFalseForHostlessGame() throws {
        let json = matchJSON(id: "11111111-1111-1111-1111-111111111111", hostId: "null")
        let match = try decoder.decode(Match.self, from: Data(json.utf8))
        // No user is ever the host of a hostless game — including a nil viewer.
        #expect(match.isHosted(by: UUID()) == false)
        #expect(match.isHosted(by: nil) == false)
    }

    @Test func isHosted_isTrueOnlyForTheHost() throws {
        let host = UUID()
        let json = matchJSON(id: "11111111-1111-1111-1111-111111111111", hostId: "\"\(host.uuidString)\"")
        let match = try decoder.decode(Match.self, from: Data(json.utf8))
        #expect(match.isHosted(by: host) == true)
        #expect(match.isHosted(by: UUID()) == false)
    }
}
