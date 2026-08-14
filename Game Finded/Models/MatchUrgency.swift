//
//  MatchUrgency.swift
//  Game Finded
//
//  Pure, view-agnostic read of "how urgent is this game right now?" for the feed
//  card. Turns a match's roster math into one honest, invitational line — "Last
//  spot!", "2 more to lock it in", "Filling fast" — plus a semantic level the view
//  maps to a color. Like MatchRanker / HostReputation it is side-effect-free and
//  fully unit-tested, and it never surfaces a skill signal.
//

import Foundation

/// `nonisolated` so this pure value type (and its synthesized `Equatable`) is usable
/// from any isolation — the feed card and map sheet are `@MainActor`, but the tests
/// and any future background use are not.
nonisolated enum MatchUrgency: Equatable {
    /// How loudly the view should paint the signal. The view owns the actual colors
    /// so this stays free of SwiftUI.
    nonisolated enum Level {
        case critical   // act now — last spot / almost gone
        case notice     // worth knowing — filling, needs players
        case calm       // plenty of room
    }

    case full                       // every seat taken; the game is closed
    case lastSpot                   // exactly one seat left
    case almostFull(spotsLeft: Int) // 2–3 seats left
    case needsPlayers(remaining: Int) // below the minimum needed to actually run
    case fillingFast                // past ~60% full, still roomy
    case roomy(spotsLeft: Int)      // lots of space

    /// The single most useful thing to say about this game, in priority order:
    /// full → last spot → below-minimum → almost full → filling → roomy.
    static func evaluate(_ match: Match) -> MatchUrgency {
        if match.isFull { return .full }

        let left = match.spotsLeft
        if left == 1 { return .lastSpot }

        // A small game that still needs bodies to run is more useful to flag than a
        // raw spots-left count — it tells the player their join actually matters.
        if match.minPlayers > 0, !match.meetsMinimum {
            return .needsPlayers(remaining: match.playersUntilMinimum)
        }

        if left <= 3 { return .almostFull(spotsLeft: left) }

        if match.playerCap > 0,
           Double(match.occupiedCount) / Double(match.playerCap) >= 0.6 {
            return .fillingFast
        }

        return .roomy(spotsLeft: left)
    }

    /// Warm, non-alarmist copy for the capacity line.
    var label: String {
        switch self {
        case .full:                     "Full"
        case .lastSpot:                 "Last spot!"
        case let .almostFull(left):     "Only \(left) spots left"
        case let .needsPlayers(n):      n == 1 ? "1 more to lock it in" : "\(n) more to lock it in"
        case .fillingFast:              "Filling fast"
        case let .roomy(left):          "\(left) spots open"
        }
    }

    /// An SF Symbol that reinforces the copy, or nil for the calm state.
    var systemImage: String? {
        switch self {
        // Not an hourglass: nothing is pending. The game is closed.
        case .full:         "person.2.slash"
        case .lastSpot:     "bolt.fill"
        case .almostFull:   "flame.fill"
        case .needsPlayers: "person.badge.plus"
        case .fillingFast:  "flame"
        case .roomy:        nil
        }
    }

    var level: Level {
        switch self {
        case .lastSpot, .almostFull:        .critical
        case .full, .needsPlayers, .fillingFast: .notice
        case .roomy:                        .calm
        }
    }
}
