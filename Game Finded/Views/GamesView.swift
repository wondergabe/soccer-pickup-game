//
//  GamesView.swift
//  Game Finded
//
//  The Games tab: one combined feed of hosted games to JOIN and open slots to
//  HOST. Pull to refresh. Roster caps are enforced server-side; the UI reflects
//  spots-left after each action.
//

import SwiftUI

struct GamesView: View {
    @State private var viewModel = GamesViewModel()
    @State private var slotToHost: Slot?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Games")
                .refreshable { await viewModel.load() }
                .task { await viewModel.load() }
                .sheet(item: $slotToHost) { slot in
                    HostGameSheet(slot: slot) { skill, gender, cap in
                        await viewModel.host(slot: slot, skillLevel: skill, genderMix: gender, playerCap: cap)
                    }
                }
                .alert(
                    "Heads up",
                    isPresented: Binding(
                        get: { viewModel.actionError != nil },
                        set: { if !$0 { viewModel.actionError = nil } }
                    )
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(viewModel.actionError ?? "")
                }
        }
    }

    @ViewBuilder
    private var content: some View {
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
            if viewModel.matches.isEmpty && viewModel.openSlots.isEmpty {
                ContentUnavailableView(
                    "No Games Right Now",
                    systemImage: "sportscourt",
                    description: Text("Check back soon — new field slots open up regularly.")
                )
            } else {
                List {
                    if !viewModel.matches.isEmpty {
                        Section("Join a game") {
                            ForEach(viewModel.matches) { match in
                                MatchRow(match: match, currentUserId: viewModel.currentUserId) {
                                    Task { await viewModel.toggleJoin(match) }
                                }
                            }
                        }
                    }
                    if !viewModel.openSlots.isEmpty {
                        Section("Open to host") {
                            ForEach(viewModel.openSlots) { slot in
                                SlotHostRow(slot: slot) { slotToHost = slot }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Rows

private struct MatchRow: View {
    let match: Match
    let currentUserId: UUID?
    let onToggle: () -> Void

    private var joined: Bool { match.isJoined(by: currentUserId) }
    private var isHost: Bool { match.isHosted(by: currentUserId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(match.slot?.facility?.name ?? "Pickup game")
                    .font(.headline)
                Spacer()
                if let size = match.slot?.fieldSize {
                    ChipView(text: size)
                }
            }

            if let slot = match.slot {
                Label(timeRange(for: slot), systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text("\(skillLabel) · \(genderLabel)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Text("\(match.joinedCount)/\(match.playerCap) players")
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(match.isFull ? .red : .green)
                Spacer()
                trailingControl
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var trailingControl: some View {
        if isHost {
            Text("Hosting").font(.caption.bold()).foregroundStyle(.secondary)
        } else if joined {
            Button("Leave", role: .destructive, action: onToggle)
                .buttonStyle(.bordered)
        } else if match.isFull {
            Text("FULL").font(.caption.bold()).foregroundStyle(.red)
        } else {
            Button("Join", action: onToggle)
                .buttonStyle(.borderedProminent)
        }
    }

    private var skillLabel: String {
        switch match.skillLevel {
        case "beginner": "Beginner"
        case "intermediate": "Intermediate"
        case "advanced": "Advanced"
        default: "All levels"
        }
    }

    private var genderLabel: String {
        switch match.genderMix {
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Coed"
        }
    }
}

private struct SlotHostRow: View {
    let slot: Slot
    let onHost: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(slot.facility?.name ?? "Open field")
                    .font(.headline)
                Spacer()
                ChipView(text: slot.fieldSize)
            }

            if let city = slot.facility?.city {
                Text(city).font(.subheadline).foregroundStyle(.secondary)
            }

            HStack {
                Label(timeRange(for: slot), systemImage: "clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Host", action: onHost)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ChipView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.tint.opacity(0.15), in: Capsule())
    }
}

// MARK: - Shared formatting

private func timeRange(for slot: Slot) -> String {
    let start = slot.startTime.formatted(date: .abbreviated, time: .shortened)
    let end = slot.endTime.formatted(date: .omitted, time: .shortened)
    return "\(start) – \(end)"
}
