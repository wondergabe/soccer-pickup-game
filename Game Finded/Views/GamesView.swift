//
//  GamesView.swift
//  Game Finded
//
//  The Games tab: an "Up Next" hero for the player's next confirmed game, then a
//  browse-and-join feed of hosted games. Games are grouped by day and ranked within
//  each day; when we know the player's location the feed flattens nearest-first.
//  Approved hosts get a ＋ button to create a game from an open slot.
//

import SwiftUI
import MapKit

struct GamesView: View {
    /// One inset shared by the filter bar, feed, and skeletons so every element
    /// lines up on the same left/right margin across every iPhone width.
    private let hPad: CGFloat = 16
    /// Consistent vertical breathing room between cards and around the feed.
    private let cardSpacing: CGFloat = 14

    let viewModel: GamesViewModel
    @State private var showHostPicker = false
    // Home post-game flow: log stats, then optionally rate the host.
    @State private var statsPrompt: Match?
    @State private var rateHostPrompt: Match?
    // "Same time next week?" rebook destination.
    @State private var rebookMatch: Match?

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            VStack(spacing: 0) {
                header
                content
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationDestination(item: $rebookMatch) { match in
                MatchDetailView(matchId: match.id, viewModel: viewModel)
            }
            .sensoryFeedback(.selection, trigger: viewModel.vibeFilter)
            .sensoryFeedback(.selection, trigger: viewModel.genderFilter)
            .sensoryFeedback(.selection, trigger: viewModel.spotsOnly)
            .sensoryFeedback(.selection, trigger: viewModel.radiusFilter)
            .task { await viewModel.requestLocation() }
            .toolbar(.hidden, for: .navigationBar)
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
            .sheet(item: $statsPrompt) { match in
                StatsLogSheet(matchId: match.id) {
                    Task { await viewModel.load() }
                    // Follow up with host rating if it hasn't been rated and the viewer
                    // isn't the host.
                    if !match.isHosted(by: viewModel.currentUserId),
                       !viewModel.ratedMatchIds.contains(match.id) {
                        rateHostPrompt = match
                    }
                }
            }
            .sheet(item: $rateHostPrompt) { match in
                RateHostSheet(hostName: match.hostId.flatMap { viewModel.players[$0]?.displayName } ?? "your host") { stars in
                    await viewModel.rateHost(match, stars: stars)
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

    /// A branded top header: the app mark sits right beside the "Games" title so the
    /// logo reads as intentional, and the host action lives on the trailing edge.
    private var header: some View {
        HStack(alignment: .center, spacing: 11) {
            BrandMark(size: 32)
            Text("Games")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            if viewModel.isHost {
                Button {
                    showHostPicker = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Brand.primary)
                        .frame(width: 38, height: 38)
                        .background(Brand.primary.opacity(0.14), in: Circle())
                }
                .accessibilityLabel("Host a Game")
            }
        }
        .padding(.horizontal, hPad)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ScrollView {
                VStack(spacing: cardSpacing) {
                    ForEach(0..<5, id: \.self) { _ in SkeletonCard() }
                }
                .padding(.horizontal, hPad)
                .padding(.top, 12)
                .shimmering()
            }
            .background(Brand.background)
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
            if viewModel.matches.isEmpty && viewModel.upNextMatch == nil {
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
                .background(Brand.background)
            }
        }
    }

    // MARK: - Filter bar

    private var filterBar: some View {
        @Bindable var viewModel = viewModel

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Vibe", selection: $viewModel.vibeFilter) {
                        Text("Any vibe").tag(Vibe?.none)
                        ForEach(Vibe.allCases) { vibe in
                            Text(vibe.title).tag(Vibe?(vibe))
                        }
                    }
                } label: {
                    FilterChip(title: viewModel.vibeFilter?.title ?? "Vibe", active: viewModel.vibeFilter != nil)
                }

                Menu {
                    Picker("Gender", selection: $viewModel.genderFilter) {
                        Text("Any").tag(String?.none)
                        Text("Co-ed").tag(String?("coed"))
                        Text("Men's").tag(String?("mens"))
                        Text("Women's").tag(String?("womens"))
                    }
                } label: {
                    FilterChip(title: viewModel.genderFilter == nil ? "Type" : genderTitle, active: viewModel.genderFilter != nil)
                }

                Button {
                    withAnimation { viewModel.spotsOnly.toggle() }
                } label: {
                    FilterChip(title: "Spots available", active: viewModel.spotsOnly, showsChevron: false)
                }
                .buttonStyle(.plain)

                // Distance filter appears only once we have a location to measure from.
                if viewModel.userLocation != nil {
                    Menu {
                        Picker("Distance", selection: $viewModel.radiusFilter) {
                            Text("Any distance").tag(Double?.none)
                            Text("Within 2 mi").tag(Double?(2))
                            Text("Within 5 mi").tag(Double?(5))
                            Text("Within 10 mi").tag(Double?(10))
                            Text("Within 25 mi").tag(Double?(25))
                        }
                    } label: {
                        FilterChip(title: radiusTitle, active: viewModel.radiusFilter != nil)
                    }
                }
            }
            .padding(.horizontal, hPad)
            .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private var radiusTitle: String {
        guard let radius = viewModel.radiusFilter else { return "Distance" }
        return "Within \(Int(radius)) mi"
    }

    // MARK: - Feed

    @ViewBuilder
    private var feed: some View {
        let games = viewModel.visibleMatches()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: cardSpacing, pinnedViews: [.sectionHeaders]) {
                if let upNext = viewModel.upNextMatch {
                    UpNextHero(match: upNext, viewModel: viewModel)
                        .padding(.top, 12)
                } else if let prompt = viewModel.postGamePrompt {
                    PostGameCard(
                        match: prompt,
                        onLog: { statsPrompt = prompt },
                        onDismiss: { viewModel.dismissPostGame(prompt.id) },
                        rebook: viewModel.rebookSuggestion(for: prompt),
                        onRebook: { rebookMatch = viewModel.rebookSuggestion(for: prompt) }
                    )
                    .padding(.top, 12)
                }

                if games.isEmpty {
                    filteredEmptyState
                        .padding(.top, viewModel.upNextMatch == nil ? 40 : 24)
                } else if viewModel.userLocation != nil {
                    // Location granted → one nearest-first list with a distance per card.
                    nearbySection(viewModel.sortedByDistance(games))
                } else {
                    groupedSections(games)
                }
            }
            .padding(.horizontal, hPad)
            .padding(.top, viewModel.upNextMatch == nil ? 12 : 0)
            .padding(.bottom, 16)
            .brandAnimation(.default, value: viewModel.matches)
        }
        .refreshable {
            Haptics.tap()
            await viewModel.load()
        }
    }

    /// Flattened, nearest-first list shown once we know where the player is.
    private func nearbySection(_ games: [Match]) -> some View {
        ForEach(games) { match in
            matchLink(match, distance: viewModel.distanceMiles(to: match))
        }
    }

    /// Day-grouped feed; matches within each day are ranked by relevance.
    private func groupedSections(_ games: [Match]) -> some View {
        ForEach(DaySection.group(games)) { section in
            Section {
                ForEach(viewModel.ranked(section.matches)) { match in
                    matchLink(match, distance: nil)
                }
            } header: {
                DayHeader(title: section.title)
            }
        }
    }

    /// A tappable MatchCard wired to detail navigation + the favorite heart.
    private func matchLink(_ match: Match, distance: Double?) -> some View {
        NavigationLink {
            MatchDetailView(matchId: match.id, viewModel: viewModel)
        } label: {
            MatchCard(
                match: match,
                currentUserId: viewModel.currentUserId,
                players: viewModel.players,
                distanceMiles: distance,
                isFavorite: isFavorite(match),
                onToggleFavorite: favoriteToggle(for: match),
                onQuickJoin: quickJoin(for: match)
            )
        }
        .buttonStyle(PressableCardStyle())
    }

    /// A one-tap join closure for quick-join-eligible games, else nil (no CTA).
    private func quickJoin(for match: Match) -> (() -> Void)? {
        guard viewModel.quickJoinEligible(match) else { return nil }
        return { Task { await viewModel.quickJoin(match) } }
    }

    private func isFavorite(_ match: Match) -> Bool {
        guard let facilityId = match.slot?.facilityId else { return false }
        return viewModel.favoriteFacilityIds.contains(facilityId)
    }

    private func favoriteToggle(for match: Match) -> (() -> Void)? {
        guard let facilityId = match.slot?.facilityId else { return nil }
        return { Task { await viewModel.toggleFavorite(facilityId: facilityId) } }
    }

    // MARK: - Designed empty states (per filter combination)

    private var filteredEmptyState: some View {
        ContentUnavailableView {
            Label(filteredEmptyTitle, systemImage: "line.3.horizontal.decrease.circle")
        } description: {
            Text(filteredEmptyMessage)
        } actions: {
            if viewModel.hasActiveFilters {
                Button("Clear Filters") { withAnimation { viewModel.clearFilters() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var filteredEmptyTitle: String {
        if let vibe = viewModel.vibeFilter { return "No \(vibe.title.lowercased()) games" }
        if viewModel.radiusFilter != nil { return "Nothing nearby" }
        if viewModel.spotsOnly { return "No open spots" }
        if viewModel.genderFilter != nil { return "No games match" }
        return "No games match"
    }

    /// A friendly, filter-aware sentence, e.g. "No casual games with open spots
    /// within 5 mi match right now — new games post throughout the week."
    private var filteredEmptyMessage: String {
        var clause = "No games"
        if let vibe = viewModel.vibeFilter { clause += " with a \(vibe.title.lowercased()) vibe" }
        if viewModel.spotsOnly { clause += " with open spots" }
        if let gender = viewModel.genderFilter { clause += " (\(genderLabel(gender)))" }
        if let radius = viewModel.radiusFilter { clause += " within \(Int(radius)) mi" }
        clause += " match right now."
        return clause + (viewModel.hasActiveFilters
            ? " Try clearing a filter — new games post throughout the week."
            : " Check back soon — new games post throughout the week.")
    }

    // MARK: - Labels

    private var genderTitle: String { genderLabel(viewModel.genderFilter ?? "") }

    private func genderLabel(_ raw: String) -> String {
        switch raw {
        case "coed": "Co-ed"
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Type"
        }
    }
}

// MARK: - Up Next hero

/// A pinned hero for the player's next confirmed game: a live countdown and, once
/// kickoff is within three hours, directions plus the gate code / parking note so
/// they can walk straight in.
private struct UpNextHero: View {
    let match: Match
    let viewModel: GamesViewModel

    @Environment(\.openURL) private var openURL

    /// Kickoff is "soon" (show directions + arrival details) within three hours.
    private static let soonWindow: TimeInterval = 3 * 3600

    private var start: Date? { match.slot?.startTime }
    private var isSoon: Bool {
        guard let start else { return false }
        let delta = start.timeIntervalSinceNow
        return delta > -Self.soonWindow && delta <= Self.soonWindow
    }

    var body: some View {
        NavigationLink {
            MatchDetailView(matchId: match.id, viewModel: viewModel)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    PulsingDot(color: Brand.primary)
                    Text("UP NEXT")
                        .font(.caption.weight(.bold)).tracking(0.6)
                        .foregroundStyle(Brand.primary)
                    Spacer()
                    if let start {
                        TimelineView(.periodic(from: Date(), by: 1)) { context in
                            Text(Self.countdown(from: context.date, to: start))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(match.slot?.facility?.name ?? "Your game")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                    if let slot = match.slot {
                        Text("\(slot.fieldSize) · \(slot.startTime.formatted(date: .abbreviated, time: .shortened))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                if isSoon { arrivalDetails }
            }
            .card()
        }
        .buttonStyle(PressableCardStyle())
    }

    @ViewBuilder
    private var arrivalDetails: some View {
        if let facility = match.slot?.facility {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                if let coordinate = coordinate(for: facility) {
                    Button {
                        Haptics.tap()
                        openDirections(facility, coordinate)
                    } label: {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
                }
                if let code = facility.gateCode, !code.isEmpty {
                    Label {
                        Text("Gate code ") + Text(code).font(.subheadline.weight(.bold).monospaced())
                    } icon: {
                        Image(systemName: "lock.fill").foregroundStyle(Brand.primary)
                    }
                    .font(.subheadline)
                }
                if let note = facility.parkingNote, !note.isEmpty {
                    Label(note, systemImage: "parkingsign")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func coordinate(for facility: Facility) -> CLLocationCoordinate2D? {
        guard let lat = facility.latitude, let lon = facility.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func openDirections(_ facility: Facility, _ coordinate: CLLocationCoordinate2D) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = facility.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    /// "in 2h 14m" / "in 45m 12s" / "in 38s" / "Starting now".
    static func countdown(from now: Date, to start: Date) -> String {
        let seconds = Int(start.timeIntervalSince(now))
        guard seconds > 0 else { return "Starting now" }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        if h >= 1 { return "in \(h)h \(m)m" }
        if m >= 1 { return "in \(m)m \(s)s" }
        return "in \(s)s"
    }
}

// MARK: - Post-game prompt

/// A dismissible "how'd it go?" card shown above the feed when the player has an
/// ended, unlogged game. Tapping Log opens the stats sheet (host rating follows).
private struct PostGameCard: View {
    let match: Match
    let onLog: () -> Void
    let onDismiss: () -> Void
    /// Next week's matching game, if one exists — enables the rebook CTA.
    var rebook: Match? = nil
    var onRebook: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("How'd it go?", systemImage: "flag.checkered").font(.headline)
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            Text("\(match.slot?.facility?.name ?? "Your game") just wrapped — log your stats.")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onLog) {
                Text("Log stats").frame(maxWidth: .infinity).frame(height: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)

            // One-tap into next week's game while momentum's high.
            if let rebook, let start = rebook.slot?.startTime {
                Button(action: onRebook) {
                    Label("Same time next week? · \(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))",
                          systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.primary)
            }
        }
        .card()
        .brandTransition(Motion.cardTransition)
    }
}

// MARK: - Pinned day header

private struct DayHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.bold)).tracking(0.5)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .padding(.leading, 2)
            .background(Brand.background)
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
