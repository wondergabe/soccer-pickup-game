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
    var actionError: String?
    var isDeleting = false

    private let legalService: LegalServicing

    init(legalService: LegalServicing = LegalService()) {
        self.legalService = legalService
    }

    func load() async {
        state = .loading
        do {
            policy = try await legalService.fetchAccountDeletionPolicy()
            state = .loaded
        } catch {
            state = .error("Account deletion information is not available right now.")
        }
    }

    @discardableResult
    func deleteAccount() async -> Bool {
        actionError = nil
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await legalService.deleteAccount()
            Haptics.success()
            return true
        } catch {
            actionError = "Account deletion could not be completed. Please try again."
            return false
        }
    }
}
