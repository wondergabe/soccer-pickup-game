//
//  PaymentHistoryViewModel.swift
//  Game Finded
//
//  Loads the signed-in player's ledger-backed payment history for PaymentHistoryView.
//

import Foundation
import Observation

@MainActor
@Observable
final class PaymentHistoryViewModel {

    enum LoadState {
        case loading
        case loaded([PaymentRecord])
        case error(String)
    }

    private(set) var state: LoadState = .loading

    private let payments: PaymentServicing

    init(payments: PaymentServicing? = nil) {
        // Constructed here (not a default arg) so the @MainActor PaymentService
        // initializer runs on the main actor.
        self.payments = payments ?? PaymentService()
    }

    func load() async {
        state = .loading
        do {
            state = .loaded(try await payments.fetchPaymentHistory())
        } catch {
            state = .error(error.localizedDescription)
        }
    }
}
