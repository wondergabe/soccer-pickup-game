//
//  LegalLifecycleTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct AccountDeletionViewModelTests {
    @Test func deletionCompletesImmediately() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let deleted = await viewModel.deleteAccount()

        #expect(deleted)
        #expect(service.deleteAccountCallCount == 1)
    }

    @Test func deletionFailureSurfacesActionError() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        service.deleteAccountError = TestError.notStubbed
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let deleted = await viewModel.deleteAccount()

        #expect(deleted == false)
        #expect(viewModel.actionError != nil)
    }
}

private extension AccountDeletionPolicy {
    static func fixture() -> AccountDeletionPolicy {
        AccountDeletionPolicy(
            deletionSummary: "Profile data is deleted.",
            retentionSummary: "Required service records may be retained.",
            reservationSummary: "Future paid reservations are resolved automatically.",
            completionTiming: "Account access is disabled immediately."
        )
    }
}
