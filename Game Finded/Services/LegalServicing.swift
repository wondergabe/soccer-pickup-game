//
//  LegalServicing.swift
//  Game Finded
//
//  Contract for signup acceptance records and account-deletion requests.
//

import Foundation

protocol LegalServicing {
    /// Signed-in user's acceptance rows, newest first.
    func fetchAcceptances() async throws -> [TermsAcceptance]

    /// Records the versions of the signup documents bundled in this app.
    func recordSignupAcceptance() async throws

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy
    func fetchAccountDeletionRequest() async throws -> AccountDeletionRequest?
    func requestAccountDeletion() async throws -> AccountDeletionRequest
}
