//
//  DiscoveryView.swift
//  Game Finded
//
//  The Nearby tab: upcoming games plotted on a MapKit map. Nearby games collapse
//  into count-badge clusters that zoom-to-fit on tap; a single pin selects the
//  game and raises a floating preview card (the shared MatchCard) over a still-
//  interactive map, with one-tap quick-join and tap-through to MatchDetailView.
//  The feed's filter chips (shared GameFilterBar) plus native search narrow what's
//  plotted — all off the shared GamesViewModel, so join/leave stays in sync.
//

import SwiftUI
import MapKit

struct DiscoveryView: View {
    let viewModel: GamesViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera: MapCameraPosition = .automatic
    @State private var selectedMatchId: UUID?
    @State private var detailMatch: Match?
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var searchText = ""
    /// A tapped same-venue cluster, raised as a pick-a-time list.
    @State private var timesStack: FacilityTimes?

    var body: some View {
        NavigationStack {
            Group {
                if allMappable.isEmpty {
                    emptyState
                } else {
                    mapStack
                }
            }
            .navigationTitle("Nearby")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search facilities or cities")
            .navigationDestination(item: $detailMatch) { match in
                MatchDetailView(matchId: match.id, viewModel: viewModel)
            }
            .sheet(item: $timesStack) { stack in
                FacilityTimesSheet(
                    facilityName: stack.facilityName,
                    matches: stack.matches,
                    onPick: { match in
                        timesStack = nil
                        raisePreview(match.id)
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .task { await viewModel.requestLocation() }
        }
    }

    // MARK: - Map

    private var mapStack: some View {
        map
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) { topControls }
            .overlay(alignment: .center) { if mappableGames.isEmpty { noMatchesBanner } }
            .overlay(alignment: .bottom) { previewCard }
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(clusters) { cluster in
                // Empty title: our custom pin carries the visuals; the name rides on
                // the pin's accessibility label instead of a drawn map label.
                Annotation("", coordinate: cluster.center) {
                    pin(for: cluster)
                        .accessibilityLabel(cluster.title)
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
        // Recompute clusters only once a pan/zoom settles, to avoid pins churning
        // mid-gesture.
        .onMapCameraChange(frequency: .onEnd) { context in
            visibleRegion = context.region
        }
    }

    @ViewBuilder
    private func pin(for cluster: MapCluster) -> some View {
        if let game = cluster.singleGame {
            GamePin(match: game.match, isSelected: selectedMatchId == game.id)
                .onTapGesture { select(game) }
        } else if cluster.isSingleLocation {
            // Same venue, different times — zoom can't separate identical coordinates,
            // so offer a pick-a-time list instead.
            ClusterPin(count: cluster.count, tint: cluster.tint, isSelected: cluster.contains(selectedMatchId))
                .onTapGesture { openTimes(for: cluster) }
        } else {
            ClusterPin(count: cluster.count, tint: cluster.tint, isSelected: cluster.contains(selectedMatchId))
                .onTapGesture { zoom(to: cluster) }
        }
    }

    // MARK: - Top controls (filters + legend)

    private var topControls: some View {
        VStack(spacing: 6) {
            GameFilterBar(viewModel: viewModel, horizontalPadding: 16)
            legend
                .padding(.bottom, 8)
        }
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem(color: Brand.primary, label: "Open")
            legendItem(color: .orange, label: "Filling")
            legendItem(color: .red, label: "Full")
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.secondary)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
        }
    }

    // MARK: - Preview card

    @ViewBuilder
    private var previewCard: some View {
        if let game = selectedGame {
            VStack(spacing: 0) {
                Capsule()
                    .fill(.secondary.opacity(0.4))
                    .frame(width: 36, height: 5)
                    .padding(.bottom, 8)

                Button {
                    Haptics.tap()
                    detailMatch = game.match
                } label: {
                    MatchCard(
                        match: game.match,
                        currentUserId: viewModel.currentUserId,
                        players: viewModel.players,
                        distanceMiles: viewModel.distanceMiles(to: game.match),
                        onQuickJoin: quickJoin(for: game.match)
                    )
                }
                .buttonStyle(PressableCardStyle())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .overlay(alignment: .topTrailing) { dismissButton }
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(game.id)   // slide-swap when tapping a different pin
        }
    }

    private var dismissButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : Motion.spring) { selectedMatchId = nil }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(.secondary, Color(.tertiarySystemBackground))
                .padding(8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss preview")
    }

    // MARK: - Empty / no-match states

    private var emptyState: some View {
        ContentUnavailableView(
            "No Games to Map",
            systemImage: "map",
            description: Text("Upcoming games with a known location will show up here.")
        )
    }

    private var noMatchesBanner: some View {
        VStack(spacing: 10) {
            Text("No games match your filters")
                .font(.subheadline.weight(.semibold))
            if viewModel.hasActiveFilters || !searchText.isEmpty {
                Button("Clear filters") {
                    withAnimation {
                        viewModel.clearFilters()
                        searchText = ""
                    }
                }
                .font(.subheadline.bold())
                .foregroundStyle(Brand.primary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous))
        .softCardShadow()
    }

    // MARK: - Actions

    /// Selects a game's pin and raises its preview card.
    private func select(_ game: MappableGame) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.spring) {
            selectedMatchId = game.id
        }
    }

    /// Zooms the camera to fit every game in a tapped cluster so it fans out.
    private func zoom(to cluster: MapCluster) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.spring) {
            camera = .region(cluster.boundingRegion(paddingFactor: 1.5))
        }
    }

    /// Raises the pick-a-time list for a same-venue cluster (soonest first).
    private func openTimes(for cluster: MapCluster) {
        Haptics.tap()
        let matches = cluster.games
            .map(\.match)
            .sorted { ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture) }
        timesStack = FacilityTimes(id: cluster.id, facilityName: cluster.facilityName, matches: matches)
    }

    /// Selects a game by id and raises its floating preview card (the path a chosen
    /// time from the pick-a-time list rejoins the normal single-pin flow).
    private func raisePreview(_ id: UUID) {
        withAnimation(reduceMotion ? nil : Motion.spring) {
            selectedMatchId = id
        }
    }

    /// A one-tap join closure for quick-join-eligible games, else nil (no CTA).
    private func quickJoin(for match: Match) -> (() -> Void)? {
        guard viewModel.quickJoinEligible(match) else { return nil }
        return { Task { await viewModel.quickJoin(match) } }
    }

    // MARK: - Derived data

    /// Every upcoming game that has a coordinate, ignoring filters — used to decide
    /// between the full empty state and the "no games match filters" banner.
    private var allMappable: [MappableGame] {
        let now = Date()
        return viewModel.matches.compactMap { match in
            guard (match.slot?.startTime ?? .distantPast) > now,
                  let coordinate = GamesViewModel.coordinate(for: match) else { return nil }
            return MappableGame(match: match, coordinate: coordinate)
        }
    }

    /// The games actually plotted: filter chips (via `visibleMatches`) + text search.
    private var mappableGames: [MappableGame] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return viewModel.visibleMatches().compactMap { match in
            guard let coordinate = GamesViewModel.coordinate(for: match) else { return nil }
            if !query.isEmpty {
                let name = (match.slot?.facility?.name ?? "").lowercased()
                let city = (match.slot?.facility?.city ?? "").lowercased()
                guard name.contains(query) || city.contains(query) else { return nil }
            }
            return MappableGame(match: match, coordinate: coordinate)
        }
    }

    /// The currently-selected game, if it's still visible under the active filters.
    private var selectedGame: MappableGame? {
        mappableGames.first { $0.id == selectedMatchId }
    }

    private var clusters: [MapCluster] {
        let span = visibleRegion?.span.latitudeDelta ?? 0.5
        return MapCluster.build(from: mappableGames, latitudeSpan: span)
    }
}

// MARK: - Mappable game

/// Value type pairing a game with its resolved (non-optional) coordinate.
private struct MappableGame: Identifiable {
    let match: Match
    let coordinate: CLLocationCoordinate2D
    var id: UUID { match.id }
}

// MARK: - Pick-a-time (same-venue stack)

/// The games behind one same-venue cluster pin, presented as a pick-a-time sheet.
private struct FacilityTimes: Identifiable {
    let id: String
    let facilityName: String
    let matches: [Match]
}

/// A compact list of the times available at one facility, each row carrying its own
/// fill + urgency read so a player can pick the slot that fits. Selecting a time
/// hands back to the map, which raises that game's normal preview card (with
/// quick-join). Does no I/O — it collects a choice and calls `onPick`.
private struct FacilityTimesSheet: View {
    let facilityName: String
    let matches: [Match]
    let onPick: (Match) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(matches) { match in
                        Button {
                            Haptics.tap()
                            onPick(match)
                        } label: {
                            row(match)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("^[\(matches.count) game](inflect: true) at this facility")
                }
            }
            .navigationTitle(facilityName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ match: Match) -> some View {
        let urgency = MatchUrgency.evaluate(match)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let start = match.slot?.startTime {
                    Text(start.formatted(.dateTime.weekday(.wide).hour().minute()))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                HStack(spacing: 5) {
                    Text(match.vibe.title)
                    Text("·")
                    Text(match.isPaid ? match.perHeadFeeText : "Free")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(match.joinedCount)/\(match.playerCap)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                Text(urgency.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(urgency.tint)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Clustering

/// A group of nearby games rendered as one pin. Single-game clusters render the
/// soccer-ball `GamePin`; multi-game clusters render a `ClusterPin` count badge
/// that zooms-to-fit on tap. Built greedily off the visible span, so pins spread
/// apart as the player zooms in.
private struct MapCluster: Identifiable {
    let games: [MappableGame]

    /// Stable across recomputes (lowest member id), so ForEach keeps identity.
    var id: String { games.map(\.id.uuidString).min() ?? "" }
    var count: Int { games.count }
    var singleGame: MappableGame? { count == 1 ? games[0] : nil }

    var center: CLLocationCoordinate2D { Self.centroid(games) }

    var title: String {
        count == 1 ? (games[0].match.slot?.facility?.name ?? "Pickup game") : "\(count) games"
    }

    /// Whether every game sits at effectively one venue, where zoom-to-fit can't
    /// separate the pins and the map should offer a pick-a-time list instead.
    var isSingleLocation: Bool {
        MapStack.isSingleLocation(games.map(\.coordinate))
    }

    /// The venue name for a same-location stack (falls back gracefully).
    var facilityName: String {
        games.first?.match.slot?.facility?.name ?? "This facility"
    }

    func contains(_ id: UUID?) -> Bool {
        guard let id else { return false }
        return games.contains { $0.id == id }
    }

    /// Aggregate availability: green if any game has comfortable room, else orange
    /// if any has *some* room, else red (all full).
    var tint: Color {
        if games.contains(where: { !$0.match.isFull && $0.match.spotsLeft > 3 }) { return Brand.primary }
        if games.contains(where: { !$0.match.isFull }) { return .orange }
        return .red
    }

    /// A region that fits all members, padded so pins aren't flush to the edges.
    func boundingRegion(paddingFactor: Double) -> MKCoordinateRegion {
        let lats = games.map(\.coordinate.latitude)
        let lons = games.map(\.coordinate.longitude)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                            longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * paddingFactor, 0.01),
            longitudeDelta: max((maxLon - minLon) * paddingFactor, 0.01)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    static func centroid(_ games: [MappableGame]) -> CLLocationCoordinate2D {
        guard !games.isEmpty else { return .init() }
        let lat = games.map(\.coordinate.latitude).reduce(0, +) / Double(games.count)
        let lon = games.map(\.coordinate.longitude).reduce(0, +) / Double(games.count)
        return .init(latitude: lat, longitude: lon)
    }

    /// Greedy proximity clustering: a game joins the first existing cluster whose
    /// centroid is within a span-relative threshold, else it seeds a new one.
    /// Sorting first makes the result deterministic across renders.
    static func build(from games: [MappableGame], latitudeSpan: CLLocationDegrees) -> [MapCluster] {
        let threshold = max(latitudeSpan * 0.08, 0.0009)
        var buckets: [[MappableGame]] = []
        for game in games.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            if let index = buckets.firstIndex(where: { bucket in
                let c = centroid(bucket)
                return abs(c.latitude - game.coordinate.latitude) < threshold
                    && abs(c.longitude - game.coordinate.longitude) < threshold
            }) {
                buckets[index].append(game)
            } else {
                buckets.append([game])
            }
        }
        return buckets.map(MapCluster.init)
    }
}

// MARK: - Pins

/// A soccer-ball pin tinted by availability, with a little pop when selected.
private struct GamePin: View {
    let match: Match
    let isSelected: Bool

    private var tint: Color {
        if match.isFull { return .red }
        if match.spotsLeft <= 3 { return .orange }
        return Brand.primary
    }

    var body: some View {
        Image(systemName: "soccerball")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.white)
            .padding(8)
            .background(tint.gradient, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: isSelected ? 6 : 3, y: 2)
            .scaleEffect(isSelected ? 1.25 : 1)
    }
}

/// A count badge standing in for several nearby games; tap zooms-to-fit.
private struct ClusterPin: View {
    let count: Int
    let tint: Color
    let isSelected: Bool

    var body: some View {
        Text("\(count)")
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(.white)
            .frame(minWidth: 34, minHeight: 34)
            .padding(4)
            .background(tint.gradient, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .shadow(radius: isSelected ? 6 : 3, y: 2)
            .scaleEffect(isSelected ? 1.15 : 1)
    }
}
