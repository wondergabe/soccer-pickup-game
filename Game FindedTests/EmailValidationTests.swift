//
//  EmailValidationTests.swift
//  Game FindedTests
//
//  Unit tests for AuthViewModel's pure email format check.
//

import Testing
@testable import Game_Finded

@MainActor
struct EmailValidationTests {

    @Test("Accepts well-formed addresses", arguments: [
        "gabe.ramos097@gmail.com",
        "user@example.co",
        "first.last+tag@sub.domain.io",
        "NAME@EXAMPLE.COM",
        "a_b-c%d@my-domain.com"
    ])
    func acceptsValidEmails(_ email: String) {
        #expect(AuthViewModel.isValidEmail(email))
    }

    @Test("Rejects malformed addresses", arguments: [
        "",
        "plainaddress",
        "no-at-sign.com",
        "@no-local.com",
        "no-domain@",
        "no-tld@example",
        "trailing-dot@example.",
        "spaces in@example.com",
        "double@@example.com"
    ])
    func rejectsInvalidEmails(_ email: String) {
        #expect(!AuthViewModel.isValidEmail(email))
    }
}
