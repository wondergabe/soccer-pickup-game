//
//  PlayerPositionTests.swift
//  Game FindedTests
//
//  Pins the one canonical position vocabulary and legacy normalization.
//

import Foundation
import Testing
@testable import Game_Finded

struct PlayerPositionTests {
    @Test func legacyPositionsDecodeIntoCanonicalValues() throws {
        let cases: [(String, PlayerPosition)] = [
            ("any", .any),
            ("other", .any),
            ("outfield", .any),
            ("striker", .striker),
            ("midfield", .midfield),
            ("defense", .defense),
            ("goalkeeper", .goalkeeper),
        ]

        for (legacy, expected) in cases {
            let decoded = try JSONDecoder().decode(
                PlayerPosition.self,
                from: Data("\"\(legacy)\"".utf8)
            )
            #expect(decoded == expected)
        }
    }

    @Test func canonicalPositionsEncodeAsDatabaseCodes() throws {
        let encoded = try JSONEncoder().encode(PlayerPosition.goalkeeper)
        #expect(String(decoding: encoded, as: UTF8.self) == "\"gk\"")
    }
}
