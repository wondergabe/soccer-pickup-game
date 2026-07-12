//
//  GamesView.swift
//  Game Finded
//
//  The Games tab: a pull-to-refresh list of open field slots at partner
//  facilities. Tapping through to host a game comes in Step 3.
//

import SwiftUI

struct GamesView: View {
    @State private var viewModel = GamesViewModel()

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .loading:
                    ProgressView("Finding games…")

                case .error(let message):
                    ContentUnavailableView {
                        Label("Couldn't load games", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await viewModel.load() } }
                    }

                case .loaded:
                    if viewModel.slots.isEmpty {
                        ContentUnavailableView(
                            "No Open Games",
                            systemImage: "sportscourt",
                            description: Text("Check back soon — new field slots open up regularly.")
                        )
                    } else {
                        List(viewModel.slots) { slot in
                            SlotRow(slot: slot)
                        }
                    }
                }
            }
            .navigationTitle("Games")
            .refreshable { await viewModel.load() }
            .task { await viewModel.load() }
        }
    }
}

// MARK: - Row

private struct SlotRow: View {
    let slot: Slot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(slot.facility?.name ?? "Unknown facility")
                    .font(.headline)
                Spacer()
                Text(slot.fieldSize)
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.tint.opacity(0.15), in: Capsule())
            }

            if let city = slot.facility?.city {
                Text(city)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Label(timeRange, systemImage: "clock")
                Spacer()
                Text(priceText).fontWeight(.semibold)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var timeRange: String {
        let start = slot.startTime.formatted(date: .abbreviated, time: .shortened)
        let end = slot.endTime.formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }

    private var priceText: String {
        slot.basePrice.formatted(.currency(code: "USD")) + " field"
    }
}
