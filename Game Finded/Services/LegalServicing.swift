//
//  LegalServicing.swift
//  Game Finded
//
//  Contract for recording that a user accepted a legal document. ViewModels
//  depend on this protocol (not the concrete service), so consent behaviour can
//  be tested without a live backend.
//

import Foundation

protocol LegalServicing {
    /// Records the signed-in user's acceptance of `document` at its current
    /// version.
    ///
    /// Idempotent: accepting the same document version twice records once, so
    /// callers may safely retry (and do — see `AuthViewModel`'s pending-acceptance
    /// replay for the confirm-your-email sign-up path).
    ///
    /// The client deliberately supplies only *what* was accepted. When it was
    /// accepted, and from what address, are stamped server-side — a timestamp the
    /// client chose is not evidence of anything.
    func recordAcceptance(of document: LegalDocument) async throws

    /// The signed-in user's acceptances, newest first. Used to tell whether a
    /// player has agreed to the current version of a document.
    func fetchAcceptances() async throws -> [TermsAcceptance]
}

extension LegalServicing {
    /// Records every document in a signup consent in one go. Failures propagate,
    /// so the caller decides whether a missed record is fatal.
    func recordSignupAcceptance() async throws {
        for document in SignupConsent.documents {
            try await recordAcceptance(of: document)
        }
    }
}
