//
//  PasswordResetTests.swift
//  Game FindedTests
//
//  Unit tests for AuthViewModel.resetPassword's client-side validation guard —
//  the branch that runs before any network call, so it stays deterministic and
//  offline. The success path talks to Supabase directly (AuthViewModel predates
//  the protocol-DI convention) and is verified manually; see QA notes.
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct PasswordResetTests {

    @Test("Empty email is rejected with a prompt to enter one first")
    func emptyEmail() async {
        let auth = AuthViewModel()
        await auth.resetPassword(email: "")
        #expect(auth.errorMessage != nil)
        #expect(auth.infoMessage == nil)
    }

    @Test("Malformed email is rejected before any request is sent")
    func malformedEmail() async {
        let auth = AuthViewModel()
        await auth.resetPassword(email: "not-an-email")
        #expect(auth.errorMessage != nil)
        #expect(auth.infoMessage == nil)
    }

    @Test("Whitespace-only email is rejected")
    func whitespaceEmail() async {
        let auth = AuthViewModel()
        await auth.resetPassword(email: "   ")
        #expect(auth.errorMessage != nil)
        #expect(auth.infoMessage == nil)
    }
}
