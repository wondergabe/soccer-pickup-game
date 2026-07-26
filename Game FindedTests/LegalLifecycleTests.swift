//
//  LegalLifecycleTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct AccountDeletionViewModelTests {
    @Test func requestReturnsDurableStatus() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        service.deletionRequestResult = .success(nil)
        service.requestDeletionResult = .success(.fixture(status: .pendingReview))
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let requested = await viewModel.requestDeletion()

        #expect(requested)
        #expect(viewModel.request?.status == .pendingReview)
        #expect(service.requestDeletionCallCount == 1)
    }

    @Test func requestFailureSurfacesActionError() async {
        let service = MockLegalService()
        service.deletionPolicyResult = .success(.fixture())
        service.deletionRequestResult = .success(nil)
        service.requestDeletionResult = .failure(TestError.notStubbed)
        let viewModel = AccountDeletionViewModel(legalService: service)
        await viewModel.load()

        let requested = await viewModel.requestDeletion()

        #expect(requested == false)
        #expect(viewModel.actionError != nil)
    }
}

private extension AccountDeletionPolicy {
    static func fixture() -> AccountDeletionPolicy {
        AccountDeletionPolicy(
            deletionSummary: "Profile data is deleted.",
            retentionSummary: "Required service records may be retained.",
            reservationSummary: "Future paid reservations are resolved first.",
            completionTiming: "Track progress in the app."
        )
    }
}

private extension AccountDeletionRequest {
    static func fixture(status: AccountDeletionStatus) -> AccountDeletionRequest {
        AccountDeletionRequest(
            id: UUID(),
            status: status,
            requestedAt: Date(timeIntervalSince1970: 1_800_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            userVisibleStatus: "Pending review"
        )
    }
}
