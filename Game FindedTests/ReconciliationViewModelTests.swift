//
//  ReconciliationViewModelTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct ReconciliationViewModelTests {
    @Test func loadPopulatesCountsAndDefaultsToOpenFindings() async {
        let service = MockReconciliationService()
        service.findingsResult = .success([
            Fixtures.reconciliationFinding(kind: "refund_mismatch"),
            Fixtures.reconciliationFinding(kind: "recovered", severity: "info", resolved: true),
        ])
        let viewModel = ReconciliationViewModel(service: service)

        await viewModel.load()

        #expect(viewModel.state == .loaded)
        #expect(viewModel.findings.count == 2)
        #expect(viewModel.visibleFindings.count == 1)
        #expect(viewModel.unresolvedCount == 1)
        #expect(viewModel.errorCount == 1)
        #expect(viewModel.recoveredCount == 1)
        #expect(service.fetchCallCount == 1)
    }

    @Test func allScopeIncludesResolvedHistory() async {
        let service = MockReconciliationService()
        service.findingsResult = .success([
            Fixtures.reconciliationFinding(),
            Fixtures.reconciliationFinding(kind: "recovered", resolved: true),
        ])
        let viewModel = ReconciliationViewModel(service: service)
        await viewModel.load()

        viewModel.scope = .all

        #expect(viewModel.visibleFindings.count == 2)
    }

    @Test func resolvingFindingUpdatesTheLocalQueue() async {
        let finding = Fixtures.reconciliationFinding()
        let service = MockReconciliationService()
        service.findingsResult = .success([finding])
        let viewModel = ReconciliationViewModel(service: service)
        await viewModel.load()

        await viewModel.setResolved(true, finding: finding)

        #expect(viewModel.unresolvedCount == 0)
        #expect(viewModel.visibleFindings.isEmpty)
        #expect(service.resolutionCalls.count == 1)
        #expect(service.resolutionCalls.first?.id == finding.id)
        #expect(service.resolutionCalls.first?.resolved == true)
    }

    @Test func failedResolutionPreservesFindingAndSurfacesError() async {
        let finding = Fixtures.reconciliationFinding()
        let service = MockReconciliationService()
        service.findingsResult = .success([finding])
        service.mutationError = TestError.notStubbed
        let viewModel = ReconciliationViewModel(service: service)
        await viewModel.load()

        await viewModel.setResolved(true, finding: finding)

        #expect(viewModel.unresolvedCount == 1)
        #expect(viewModel.actionError != nil)
    }

    @Test func modelMapsOperatorCopyAndAmounts() {
        let finding = Fixtures.reconciliationFinding(
            kind: "amount_mismatch",
            stripeAmountCents: 2_000,
            ledgerAmountCents: 1_500
        )

        #expect(finding.title == "Charge amount mismatch")
        #expect(finding.amountComparison?.contains("$20.00") == true)
        #expect(finding.amountComparison?.contains("$15.00") == true)
    }
}
