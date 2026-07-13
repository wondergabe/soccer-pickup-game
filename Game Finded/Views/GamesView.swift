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
    let viewModel: GamesViewModel
    @State private var showHostPicker = false

    // Feed filters (client-side).
    @State private var skillFilter: String?
    @State private var genderFilter: String?
    @State private var spotsOnly = false

    private var filteredMatches: [Match] {
        let now = Date()
        return viewModel.matches.filter { match in
            // Only games that haven't kicked off yet are joinable.
            (match.slot?.startTime ?? .distantPast) > now
                && (skillFilter == nil || match.skillLevel == skillFilter)
                && (genderFilter == nil || match.genderMix == genderFilter)
                && (!spotsOnly || !match.isFull)
        }
    }

    var body: some View {
        NavigationStack {
            content
                .sensoryFeedback(.selection, trigger: skillFilter)
                .sensoryFeedback(.selection, trigger: genderFilter)
                .sensoryFeedback(.selection, trigger: spotsOnly)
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
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(0..<5, id: \.self) { _ in SkeletonCard() }
                }
                .padding(.horizontal)
                .padding(.top)
                .shimmering()
            }
            .background(Color(.systemGroupedBackground))
            .allowsHitTesting(false)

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
                VStack(spacing: 0) {
                    filterBar
                    Divider()
                    feed
                }
                .background(Color(.systemGroupedBackground))
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Skill", selection: $skillFilter) {
                        Text("All levels").tag(String?.none)
                        Text("Beginner").tag(String?("beginner"))
                        Text("Intermediate").tag(String?("intermediate"))
                        Text("Advanced").tag(String?("advanced"))
                    }
                } label: {
                    FilterChip(title: skillFilter == nil ? "Skill" : skillTitle, active: skillFilter != nil)
                }

                Menu {
                    Picker("Gender", selection: $genderFilter) {
                        Text("Any").tag(String?.none)
                        Text("Co-ed").tag(String?("coed"))
                        Text("Men's").tag(String?("mens"))
                        Text("Women's").tag(String?("womens"))
                    }
                } label: {
                    FilterChip(title: genderFilter == nil ? "Type" : genderTitle, active: genderFilter != nil)
                }

                Button {
                    withAnimation { spotsOnly.toggle() }
                } label: {
                    FilterChip(title: "Spots available", active: spotsOnly, showsChevron: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var feed: some View {
        let games = filteredMatches
        if games.isEmpty {
            ContentUnavailableView(
                "No Games Match",
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text("Try clearing your filters.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                    ForEach(DaySection.group(games)) { section in
                        Section {
                            ForEach(section.matches) { match in
                                NavigationLink {
                                    MatchDetailView(matchId: match.id, viewModel: viewModel)
                                } label: {
                                    MatchCard(
                                        match: match,
                                        currentUserId: viewModel.currentUserId,
                                        players: viewModel.players
                                    )
                                }
                                .buttonStyle(PressableCardStyle())
                            }
                        } header: {
                            DayHeader(title: section.title)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
                .animation(.default, value: viewModel.matches)
            }
        }
    }

    private var skillTitle: String {
        switch skillFilter {
        case "beginner": "Beginner"
        case "intermediate": "Intermediate"
        case "advanced": "Advanced"
        default: "Skill"
        }
    }

    private var genderTitle: String {
        switch genderFilter {
        case "coed": "Co-ed"
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Type"
        }
    }
}

// MARK: - Pinned day header

private struct DayHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))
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

