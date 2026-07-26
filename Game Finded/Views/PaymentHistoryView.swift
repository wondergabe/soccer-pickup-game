//
//  PaymentHistoryView.swift
//  Game Finded
//
//  A ledger-backed list of the player's payments (game, date, amount, status), each
//  on a card row. Reached from Profile → Payment History.
//

import SwiftUI

struct PaymentHistoryView: View {
    @State private var viewModel = PaymentHistoryViewModel()

    var body: some View {
        content
            .navigationTitle("Payments")
            .navigationBarTitleDisplayMode(.inline)
            .background(Brand.background)
            .task { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Brand.background)

        case .error(let message):
            ContentUnavailableView {
                Label("Couldn't load payments", systemImage: "creditcard.trianglebadge.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await viewModel.load() } }
            }

        case .loaded(let records):
            if records.isEmpty {
                ContentUnavailableView(
                    "No payments yet",
                    systemImage: "creditcard",
                    description: Text("Join a paid game and your receipts will show up here.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(records) { record in
                            NavigationLink {
                                HelpSafetyView(
                                    context: .payment(record),
                                    initialCategory: paymentCategory(record)
                                )
                            } label: {
                                PaymentRow(record: record)
                            }
                            .buttonStyle(PressableCardStyle())
                            .accessibilityHint("Opens support with this payment attached")
                        }
                    }
                    .padding()
                }
                .background(Brand.background)
            }
        }
    }

    private func paymentCategory(_ record: PaymentRecord) -> SupportCategory {
        switch record.outcome {
        case .failed: .paymentFailed
        case .refunded: .refundMissing
        case .paid: .duplicateCharge
        }
    }
}

private struct PaymentRow: View {
    let record: PaymentRecord

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.facilityName)
                    .font(.subheadline.weight(.semibold))
                if let date = record.date {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(record.statusLabel)
                .font(.caption.weight(.bold))
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
        }
        .card()
    }

    private var tint: Color {
        switch record.outcome {
        case .paid:     Brand.primary
        case .refunded: .orange
        case .failed:   .red
        }
    }
}
