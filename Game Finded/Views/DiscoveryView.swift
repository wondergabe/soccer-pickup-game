//
//  DiscoveryView.swift
//  Game Finded
//
//  The Nearby tab: upcoming games plotted on a MapKit map. Nearby games collapse
//  into count-badge clusters that zoom-to-fit on tap; a single pin selects the
//  game and raises a floating, swipe-to-dismiss preview card (the shared MatchCard)
//  over a still-interactive map, with one-tap quick-join and tap-through to
//  MatchDetailView. The feed's filter chips (shared GameFilterBar) plus native
//  search narrow what's plotted — all off the shared GamesViewModel, so join/leave
//  stays in sync. Chrome uses the app's brand tokens (soft scrim, floating pills,
//  layered card shadow) so the map reads as part of the same app as the feed.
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
    /// Live downward drag offset of the preview card (swipe-to-dismiss).
    @State private var cardDrag: CGFloat = 0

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
            .task { await viewModel.requestLocation() }
            // Reset only when a card is coming *in*. Zeroing it on dismissal would
            // animate the offset back while the removal transition slides the card
            // down — the two fight and the exit stutters.
            .onChange(of: selectedMatchId) { _, newValue in
                if newValue != nil { cardDrag = 0 }
            }
        }
    }

    // MARK: - Map

    private var mapStack: some View {
        map
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) { filterScrim }
            .overlay(alignment: .bottomLeading) {
                if selectedGame == nil { legendPill }
            }
            .overlay(alignment: .center) {
                if mappableGames.isEmpty { noMatchesBanner }
            }
            .overlay(alignment: .bottom) { previewCard }
            .brandAnimation(.snappy, value: selectedMatchId)
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(clusters) { cluster in
                // Empty title: the custom pin carries the visuals; the facility name
                // rides on the pin's accessibility label. Anchored at the tail tip.
                Annotation("", coordinate: cluster.center, anchor: .bottom) {
                    pin(for: cluster)
                        .accessibilityLabel(cluster.title)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
        // Recompute clusters only once a pan/zoom settles, so pins don't churn
        // mid-gesture.
        .onMapCameraChange(frequency: .onEnd) { context in
            visibleRegion = context.region
        }
    }

    @ViewBuilder
    private func pin(for cluster: MapCluster) -> some View {
        if let game = cluster.singleGame {
            Button {
                select(game)
            } label: {
                GamePin(match: game.match, isSelected: selectedMatchId == game.id)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this game")
        } else {
            Button {
                zoom(to: cluster)
            } label: {
                ClusterPin(count: cluster.count, tint: cluster.tint, isSelected: cluster.contains(selectedMatchId))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Zooms to show all games in this group")
        }
    }

    // MARK: - Filters (soft top scrim, no hard slab)

    private var filterScrim: some View {
        GameFilterBar(viewModel: viewModel, horizontalPadding: 16)
            .padding(.top, 4)
            .padding(.bottom, 12)
            .background(
                LinearGradient(
                    colors: [Color(.systemBackground).opacity(0.92), Color(.systemBackground).opacity(0)],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
            )
    }

    // MARK: - Legend (floating pill)

    private var legendPill: some View {
        HStack(spacing: 12) {
            legendItem(color: Brand.primary, label: "Open")
            legendItem(color: Brand.warning, label: "Filling")
            legendItem(color: Brand.destructive, label: "Full")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Brand.line, lineWidth: 0.5))
        .softCardShadow()
        .padding(.leading, 16)
        .padding(.bottom, 12)
        .brandTransition(.opacity)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
        }
    }

    // MARK: - Preview card (floating, swipe-to-dismiss)

    @ViewBuilder
    private var previewCard: some View {
        if let game = selectedGame {
            Button {
                Haptics.tap()
                detailMatch = game.match
            } label: {
                MatchCard(
                    match: game.match,
                    currentUserId: viewModel.currentUserId,
                    players: viewModel.players,
                    distanceMiles: viewModel.distanceMiles(to: game.match)
                )
                .overlay(alignment: .top) { grabHandle }
            }
            .buttonStyle(PressableCardStyle())
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .offset(y: cardDrag)
            .opacity(CardDismiss.opacity(for: cardDrag))
            // High-priority, not simultaneous: a recognized drag must take the
            // gesture away from the button, or releasing a dismiss swipe also
            // reads as a tap and pushes the detail screen on the way out. A plain
            // tap never trips `minimumDistance`, so the button still gets it.
            .highPriorityGesture(dismissDrag)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(game.id)   // slide-swap when tapping a different pin
        }
    }

    private var grabHandle: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.35))
            .frame(width: 36, height: 5)
            .padding(.top, 8)
    }

    /// The gesture people reach for on a floating card of this shape: it follows
    /// the finger down, rubber-bands against an upward pull, and lets go with a
    /// light tap once the release — distance plus flick — clears the threshold.
    /// All the math lives in `CardDismiss` so it can be reasoned about and tested.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                cardDrag = CardDismiss.offset(for: value.translation.height)
            }
            .onEnded { value in
                let dismissing = CardDismiss.shouldDismiss(
                    translation: value.translation.height,
                    velocity: value.velocity.height
                )
                withAnimation(reduceMotion ? nil : Motion.spring) {
                    if dismissing {
                        Haptics.tap()
                        selectedMatchId = nil
                    } else {
                        cardDrag = 0
                    }
                }
            }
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
            Image(systemName: "mappin.slash")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("No games match your filters")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
            if viewModel.hasActiveFilters || !searchText.isEmpty {
                Button("Clear filters") {
                    withAnimation {
                        viewModel.clearFilters()
                        searchText = ""
                    }
                }
                .font(.subheadline.bold())
                .foregroundStyle(Brand.primary)
                .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous))
        .softCardShadow()
        .padding(.horizontal, 40)
        .brandTransition(.opacity)
    }

    // MARK: - Actions

    /// Selects a game's pin, raises its preview card, and gently lifts the camera so
    /// the pin clears the card at the bottom of the screen.
    private func select(_ game: MappableGame) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.spring) {
            selectedMatchId = game.id
            if let span = visibleRegion?.span {
                let lifted = CLLocationCoordinate2D(
                    latitude: game.coordinate.latitude - span.latitudeDelta * 0.22,
                    longitude: game.coordinate.longitude
                )
                camera = .region(MKCoordinateRegion(center: lifted, span: span))
            }
        }
    }

    /// Zooms the camera to fit every game in a tapped cluster so it fans out.
    private func zoom(to cluster: MapCluster) {
        Haptics.tap()
        withAnimation(reduceMotion ? nil : Motion.spring) {
            camera = .region(cluster.boundingRegion(paddingFactor: 1.5))
        }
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

    func contains(_ id: UUID?) -> Bool {
        guard let id else { return false }
        return games.contains { $0.id == id }
    }

    /// Aggregate availability: green if any game has comfortable room, else amber
    /// if any has *some* room, else red (all full).
    var tint: Color {
        if games.contains(where: { !$0.match.isFull && $0.match.spotsLeft > 3 }) { return Brand.primary }
        if games.contains(where: { !$0.match.isFull }) { return Brand.warning }
        return Brand.destructive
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

/// A downward-pointing map pin: a rounded badge sitting on a tail whose tip marks
/// the exact coordinate. Shared by the game pin and the cluster badge so both read
/// as the same family.
private struct MapPin<Label: View>: View {
    let tint: Color
    let isSelected: Bool
    @ViewBuilder var label: Label

    var body: some View {
        VStack(spacing: -3) {
            label
                .foregroundStyle(.white)
                .frame(
                    minWidth: GameAccessibilityLayout.minimumTapTarget,
                    minHeight: GameAccessibilityLayout.minimumTapTarget
                )
                .padding(3)
                .background(tint.gradient, in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            PinTail()
                .fill(tint)
                .frame(width: 13, height: 9)
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: isSelected ? 7 : 3.5, y: 2.5)
        .scaleEffect(isSelected ? 1.18 : 1, anchor: .bottom)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// The little triangular tail beneath a pin badge; tip points down to the anchor.
private struct PinTail: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// A soccer-ball pin tinted by availability, with a little pop when selected.
private struct GamePin: View {
    let match: Match
    let isSelected: Bool

    private var tint: Color {
        if match.isFull { return Brand.destructive }
        if match.spotsLeft <= 3 { return Brand.warning }
        return Brand.primary
    }

    var body: some View {
        MapPin(tint: tint, isSelected: isSelected) {
            Image(systemName: "soccerball")
                .font(.system(size: 17, weight: .bold))
        }
    }
}

/// A count badge standing in for several nearby games; tap zooms-to-fit.
private struct ClusterPin: View {
    let count: Int
    let tint: Color
    let isSelected: Bool

    var body: some View {
        MapPin(tint: tint, isSelected: isSelected) {
            Text("\(count)")
                .font(.system(size: 16, weight: .heavy))
                .padding(.horizontal, 4)
        }
    }
}
