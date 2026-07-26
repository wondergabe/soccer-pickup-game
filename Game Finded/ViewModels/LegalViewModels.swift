//
//  LegalViewModels.swift
//  Game Finded
//
//  Observable account-deletion state.
//

import Foundation
import Observation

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
