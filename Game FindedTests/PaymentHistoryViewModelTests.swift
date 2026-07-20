//
//  PaymentHistoryViewModelTests.swift
//  Game FindedTests
//
//  PaymentHistoryViewModel load paths + PaymentRecord display mapping.
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct PaymentHistoryViewModelTests {

    @Test func load_success_setsRecords() async {
        let payments = MockPaymentService()
        payments.historyResult = .success([
            Fixtures.paymentRecord(),
            Fixtures.paymentRecord(status: "failed"),
        ])
        let vm = PaymentHistoryViewModel(payments: payments)

        await vm.load()

        guard case .loaded(let records) = vm.state else {
            Issue.record("Expected .loaded, got \(vm.state)")
            return
        }
        #expect(records.count == 2)
        #expect(payments.fetchHistoryCallCount == 1)
    }

    @Test func load_failure_setsError() async {
        let payments = MockPaymentService()
        payments.historyResult = .failure(TestError.notStubbed)
        let vm = PaymentHistoryViewModel(payments: payments)

        await vm.load()

        if case .error = vm.state {} else { Issue.record("Expected .error, got \(vm.state)") }
    }

    // MARK: - PaymentRecord display mapping

    @Test func record_outcomeAndLabel() {
        #expect(Fixtures.paymentRecord(amountCents: 1500).outcome == .paid)
        #expect(Fixtures.paymentRecord(status: "failed").outcome == .failed)

        let refunded = Fixtures.paymentRecord(amountCents: 1500, refundedCents: 1500, refundStatus: "refunded")
        #expect(refunded.outcome == .refunded(15))
        #expect(refunded.statusLabel.contains("Refunded"))
    }
}
