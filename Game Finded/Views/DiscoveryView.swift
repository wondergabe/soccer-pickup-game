//
//  DiscoveryView.swift
//  Game Finded
//
//  The Nearby tab: upcoming games plotted on a MapKit map as tappable pins.
//  Tapping a pin pushes the existing MatchDetailView (shared GamesViewModel, so
//  join/leave stays in sync with the feed). Reuses the coordinate + Map pattern
//  from MatchDetailView's "Where you'll play" section.
//

import SwiftUI
import MapKit

struct DiscoveryView: View {
    let viewModel: GamesViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var camera: MapCameraPosition = .automatic
    @State private var selectedMatch: Match?

    /// Upcoming games that have a facility coordinate to plot.
    private var mappableGames: [MappableGame] {
        let now = Date()
        return viewModel.matches.compactMap { match in
            guard (match.slot?.startTime ?? .distantPast) > now,
                  let coordinate = GamesViewModel.coordinate(for: match) else { return nil }
            return MappableGame(match: match, coordinate: coordinate)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if mappableGames.isEmpty {
                    ContentUnavailableView(
                        "No Games to Map",
                        systemImage: "map",
                        description: Text("Upcoming games with a known location will show up here.")
                    )
                } else {
                    map
                }
            }
            .navigationTitle("Nearby")
            .navigationDestination(item: $selectedMatch) { match in
                MatchDetailView(matchId: match.id, viewModel: viewModel)
            }
            .task { await viewModel.requestLocation() }
        }
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            ForEach(mappableGames) { game in
                Annotation(
                    game.match.slot?.facility?.name ?? "Pickup game",
                    coordinate: game.coordinate
                ) {
                    GamePin(match: game.match, isSelected: selectedMatch?.id == game.id)
                        .onTapGesture {
                            Haptics.tap()
                            withAnimation(reduceMotion ? nil : Motion.spring) {
                                selectedMatch = game.match
                            }
                        }
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
    }
}

/// Value type pairing a game with its resolved (non-optional) coordinate.
private struct MappableGame: Identifiable {
    let match: Match
    let coordinate: CLLocationCoordinate2D
    var id: UUID { match.id }
}

// MARK: - Pin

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
            .background(tint, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(radius: isSelected ? 6 : 3, y: 2)
            .scaleEffect(isSelected ? 1.25 : 1)
    }
}
