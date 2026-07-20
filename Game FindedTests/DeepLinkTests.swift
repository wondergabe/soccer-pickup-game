//
//  DeepLinkTests.swift
//  Game FindedTests
//
//  Unit tests for the pure URL → route parser covering both link forms.
//

import Testing
import Foundation
@testable import Game_Finded

struct DeepLinkTests {
    private let id = UUID(uuidString: "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F60")!

    @Test func parsesUniversalLink() {
        let url = URL(string: "https://getkickr.com/match/\(id.uuidString)")!
        #expect(DeepLink.parse(url) == .match(id))
    }

    @Test func parsesWWWHostAndTrailingSlash() {
        let url = URL(string: "https://www.getkickr.com/match/\(id.uuidString)/")!
        #expect(DeepLink.parse(url) == .match(id))
    }

    @Test func parsesCustomSchemeFallback() {
        let url = URL(string: "kickr://match/\(id.uuidString)")!
        #expect(DeepLink.parse(url) == .match(id))
    }

    @Test func matchKeywordIsCaseInsensitive() {
        let url = URL(string: "https://getkickr.com/MATCH/\(id.uuidString)")!
        #expect(DeepLink.parse(url) == .match(id))
    }

    @Test func rejectsMalformedId() {
        #expect(DeepLink.parse(URL(string: "https://getkickr.com/match/not-a-uuid")!) == nil)
    }

    @Test func rejectsWrongHost() {
        #expect(DeepLink.parse(URL(string: "https://evil.com/match/\(id.uuidString)")!) == nil)
    }

    @Test func rejectsWrongScheme() {
        #expect(DeepLink.parse(URL(string: "ftp://getkickr.com/match/\(id.uuidString)")!) == nil)
    }

    @Test func rejectsUnknownPath() {
        #expect(DeepLink.parse(URL(string: "https://getkickr.com/facility/\(id.uuidString)")!) == nil)
        #expect(DeepLink.parse(URL(string: "kickr://facility/\(id.uuidString)")!) == nil)
    }

    @Test func rejectsMissingId() {
        #expect(DeepLink.parse(URL(string: "https://getkickr.com/match")!) == nil)
    }

    @Test func webURLRoundTripsThroughParse() {
        let url = DeepLink.webURL(matchId: id)
        #expect(url.absoluteString == "https://getkickr.com/match/\(id.uuidString)")
        #expect(DeepLink.parse(url) == .match(id))
    }
}
