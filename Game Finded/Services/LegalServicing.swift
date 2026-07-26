//
//  LegalServicing.swift
//  Game Finded
//
//  Contract for legal publication, immutable consent evidence, and account
//  deletion requests.
//

import Foundation

protocol LegalServicing {
    /// Effective server publication records. The app compares them to its
    /// bundled bytes before rendering or allowing normal use.
    func fetchCurrentPublications() async throws -> [LegalDocumentPublication]

    /// Signed-in user's immutable evidence rows, newest first.
    func fetchAcceptances() async throws -> [TermsAcceptance]

    /// Atomically accepts the server-selected required publications. The client
    /// never supplies a version or checksum.
    func recordCurrentRequiredAcceptances(consentFlowVersion: String) async throws

    func fetchAccountDeletionPolicy() async throws -> AccountDeletionPolicy
    func fetchAccountDeletionRequest() async throws -> AccountDeletionRequest?
    func requestAccountDeletion() async throws -> AccountDeletionRequest
}
