//
//  LegalViewModels.swift
//  Game Finded
//
//  Observable, injected presentation state for legal access and account deletion.
//

import Foundation
import Observation

@MainActor
@Observable
final class LegalCenterViewModel {
    enum State: Equatable {
        case loading
        case ready
        case consentRequired([LegalDocumentPublication])
        case blocked([LegalPublicationBlocker])
    }

    static let consentFlowVersion = "2"

    private(set) var state: State = .loading
    private(set) var publications: [LegalDocumentPublication] = []
    var actionError: String?

    private let legalService: LegalServicing
    private let bundledDocuments: [BundledLegalDocument]

    init(
        legalService: LegalServicing = LegalService(),
        bundledDocuments: [BundledLegalDocument] = LegalDocument.bundledDescriptors
    ) {
        self.legalService = legalService
        self.bundledDocuments = bundledDocuments
    }

    func reset() {
        publications = []
        actionError = nil
        state = .loading
    }

    func load() async {
        state = .loading
        actionError = nil
        do {
            async let publicationRead = legalService.fetchCurrentPublications()
            async let acceptanceRead = legalService.fetchAcceptances()
            let (loadedPublications, acceptances) = try await (publicationRead, acceptanceRead)
            publications = loadedPublications
            let decision = LegalAccessEvaluator.evaluate(
                bundledDocuments: bundledDocuments,
                publications: loadedPublications,
                acceptances: acceptances
            )
            if !decision.blockers.isEmpty {
                state = .blocked(decision.blockers)
            } else if !decision.requiredConsent.isEmpty {
                state = .consentRequired(decision.requiredConsent)
            } else {
                state = .ready
            }
        } catch {
            state = .blocked([
                LegalPublicationBlocker(
                    code: .serviceUnavailable,
                    document: nil,
                    message: "Approved legal documents could not be verified."
                )
            ])
        }
    }

    @discardableResult
    func acceptRequiredDocuments() async -> Bool {
        actionError = nil
        do {
            try await legalService.recordCurrentRequiredAcceptances(
                consentFlowVersion: Self.consentFlowVersion
            )
            await load()
            return true
        } catch {
            actionError = "Your acceptance could not be recorded. Please try again."
            return false
        }
    }

    /// Sign-up may proceed only when the entire player-facing document set is
    /// effective and byte-compatible. No acceptance rows exist before account
    /// creation, so `requiredConsent` is expected here.
    func validateSignupPublication() async -> Bool {
        actionError = nil
        do {
            let loaded = try await legalService.fetchCurrentPublications()
            let decision = LegalAccessEvaluator.evaluate(
                bundledDocuments: bundledDocuments,
                publications: loaded,
                acceptances: []
            )
            guard decision.blockers.isEmpty else {
                actionError = "Account creation is temporarily unavailable while required legal documents are finalized."
                return false
            }
            return true
        } catch {
            actionError = "Account creation is temporarily unavailable because the approved legal documents could not be verified."
            return false
        }
    }
}

@MainActor
@Observable
final class AccountDeletionViewModel {
    enum State: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: State = .loading
    private(set) var policy: AccountDeletionPolicy?
    private(set) var request: AccountDeletionRequest?
    var actionError: String?
    var isRequesting = false

    private let legalService: LegalServicing

    init(legalService: LegalServicing = LegalService()) {
        self.legalService = legalService
    }

    func load() async {
        state = .loading
        do {
            async let policyRead = legalService.fetchAccountDeletionPolicy()
            async let requestRead = legalService.fetchAccountDeletionRequest()
            let (loadedPolicy, loadedRequest) = try await (policyRead, requestRead)
            policy = loadedPolicy
            request = loadedRequest
            state = .loaded
        } catch {
            state = .error("Account deletion information is not available right now.")
        }
    }

    @discardableResult
    func requestDeletion() async -> Bool {
        actionError = nil
        isRequesting = true
        defer { isRequesting = false }
        do {
            request = try await legalService.requestAccountDeletion()
            Haptics.success()
            return true
        } catch {
            actionError = "Your deletion request could not be submitted. Please try again."
            return false
        }
    }
}

@MainActor
@Observable
final class LegalDocumentReaderViewModel {
    enum State: Equatable {
        case loading
        case loaded(LegalDocumentPublication)
        case unavailable
    }

    private(set) var state: State = .loading
    private let legalService: LegalServicing

    init(legalService: LegalServicing = LegalService()) {
        self.legalService = legalService
    }

    func load(document: LegalDocument) async {
        state = .loading
        do {
            let publications = try await legalService.fetchCurrentPublications()
            guard let publication = publications.first(where: { $0.document == document }) else {
                state = .unavailable
                return
            }
            state = .loaded(publication)
        } catch {
            state = .unavailable
        }
    }
}
