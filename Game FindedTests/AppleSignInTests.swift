//
//  AppleSignInTests.swift
//  Game FindedTests
//
//  Unit tests for AuthViewModel's pure Sign in with Apple helpers: formatting the
//  name Apple returns and detecting a brand-new account from session timestamps.
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct AppleSignInTests {

    // MARK: - appleDisplayName(from:)

    @Test("Formats a full name into given + family")
    func fullName() {
        var components = PersonNameComponents()
        components.givenName = "Alex"
        components.familyName = "Morgan"
        #expect(AuthViewModel.appleDisplayName(from: components) == "Alex Morgan")
    }

    @Test("Given name only")
    func givenOnly() {
        var components = PersonNameComponents()
        components.givenName = "Alex"
        #expect(AuthViewModel.appleDisplayName(from: components) == "Alex")
    }

    @Test("Family name only")
    func familyOnly() {
        var components = PersonNameComponents()
        components.familyName = "Morgan"
        #expect(AuthViewModel.appleDisplayName(from: components) == "Morgan")
    }

    @Test("Nil components → nil")
    func nilComponents() {
        #expect(AuthViewModel.appleDisplayName(from: nil) == nil)
    }

    @Test("Empty components → nil")
    func emptyComponents() {
        #expect(AuthViewModel.appleDisplayName(from: PersonNameComponents()) == nil)
    }

    // MARK: - isNewAccount(createdAt:lastSignInAt:)

    @Test("Missing lastSignInAt is treated as a new account")
    func missingLastSignIn() {
        let created = Date(timeIntervalSince1970: 1_000_000)
        #expect(AuthViewModel.isNewAccount(createdAt: created, lastSignInAt: nil))
    }

    @Test("First sign-in (timestamps ~equal) is a new account")
    func firstSignIn() {
        let created = Date(timeIntervalSince1970: 1_000_000)
        // Sign-in stamped a fraction of a second after creation.
        let signedIn = created.addingTimeInterval(0.4)
        #expect(AuthViewModel.isNewAccount(createdAt: created, lastSignInAt: signedIn))
    }

    @Test("A later sign-in is a returning account")
    func returningAccount() {
        let created = Date(timeIntervalSince1970: 1_000_000)
        // Signed in two hours after the account was created.
        let signedIn = created.addingTimeInterval(60 * 60 * 2)
        #expect(!AuthViewModel.isNewAccount(createdAt: created, lastSignInAt: signedIn))
    }
}
