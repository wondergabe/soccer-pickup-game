//
//  PushRegistrationTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

struct PushRegistrationTests {
    @Test func deviceTokenUsesUnmodifiedLowercaseHexBytes() {
        let token = PushRegistration.tokenString(from: Data([0x00, 0x09, 0xaF, 0xF0, 0x7c]))
        #expect(token == "0009aff07c")
    }

    @Test func deviceTokenDoesNotAssumeAppleTokenLength() {
        #expect(PushRegistration.tokenString(from: Data()).isEmpty)
        #expect(PushRegistration.tokenString(from: Data([0xff])) == "ff")
    }
}
