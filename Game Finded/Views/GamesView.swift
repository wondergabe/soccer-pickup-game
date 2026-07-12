//
//  GamesView.swift
//  Game Finded
//
//  The Games tab: a browse-and-join feed of hosted games, grouped by day, each
//  row showing a joined/cap player count. Approved hosts get a ＋ button to create
//  a game from an open slot.
//

import SwiftUI

struct GamesView: View {
    @State private var viewModel = GamesViewModel()
    @State private var showHostPicker = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Games")
                .toolbar {
                    if viewModel.isHost {
                        ToolbarItem(placement: .primaryAction) {
                            Button {
                                showHostPicker = true
                            } label: {
                                Label("Host a Game", systemImage: "plus")
                            }
                        }
                    }
                }
                .refreshable { await viewModel.load() }
                .task {
                    await viewModel.load()
                    viewModel.startRealtime()
                }
                .sheet(isPresented: $showHostPicker) {
                    HostSlotPickerSheet(slots: viewModel.openSlots) { slot, skill, gender, cap, minPlayers, description in
                        await viewModel.host(
                            slot: slot,
                            skillLevel: skill,
                            genderMix: gender,
                            playerCap: cap,
                            minPlayers: minPlayers,
                            description: description
                        )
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
            if viewModel.matches.isEmpty {
                ContentUnavailableView(
                    "No Games Right Now",
                    systemImage: "sportscourt",
                    description: Text("Check back soon — new games are posted regularly.")
                )
            } else {
                List {
                    ForEach(DaySection.group(viewModel.matches)) { section in
                        Section(section.title) {
                            ForEach(section.matches) { match in
                                NavigationLink {
                                    MatchDetailView(matchId: match.id, viewModel: viewModel)
                                } label: {
                                    MatchRow(match: match, currentUserId: viewModel.currentUserId)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Day grouping

private struct DaySection: Identifiable {
    let id: String
    let title: String
    let matches: [Match]

    /// Groups matches into ordered day sections (Today, Tomorrow, then dates).
    static func group(_ matches: [Match]) -> [DaySection] {
        let calendar = Calendar.current
        let dated = matches
            .compactMap { match -> (Date, Match)? in
                guard let start = match.slot?.startTime else { return nil }
                return (start, match)
            }
            .sorted { $0.0 < $1.0 }

        var order: [Date] = []
        var buckets: [Date: [Match]] = [:]
        for (start, match) in dated {
            let day = calendar.startOfDay(for: start)
            if buckets[day] == nil {
                buckets[day] = []
                order.append(day)
            }
            buckets[day]?.append(match)
        }

        return order.map { day in
            DaySection(
                id: ISO8601DateFormatter().string(from: day),
                title: title(for: day, calendar: calendar),
                matches: buckets[day] ?? []
            )
        }
    }

    private static func title(for day: Date, calendar: Calendar) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

// MARK: - Row

private struct MatchRow: View {
    let match: Match
    let currentUserId: UUID?

    private var joined: Bool { match.isJoined(by: currentUserId) }
    private var isHost: Bool { match.isHosted(by: currentUserId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(match.slot?.facility?.name ?? "Pickup game")
                    .font(.headline)
                Spacer()
                if let start = match.slot?.startTime {
                    Text(start.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "person.2.fill")
                    Text("\(match.joinedCount)/\(match.playerCap)")
                }
                .font(.subheadline).fontWeight(.semibold)
                .foregroundStyle(match.isFull ? .red : .primary)
            }

            HStack {
                if let city = match.slot?.facility?.city {
                    Text(city).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                trailingControl
            }
        }
        .padding(.vertical, 4)
    }

    private var subtitle: String {
        let size = match.slot?.fieldSize ?? ""
        return "Indoor · \(size) · \(skillLabel) · \(genderLabel)"
    }

    @ViewBuilder
    private var trailingControl: some View {
        if isHost {
            Text("Hosting").font(.caption.bold()).foregroundStyle(.secondary)
        } else if joined {
            Label("Joined", systemImage: "checkmark")
                .font(.caption.bold()).foregroundStyle(.green)
        } else if match.isFull {
            Text("FULL").font(.caption.bold()).foregroundStyle(.red)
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
