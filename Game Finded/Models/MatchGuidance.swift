//
//  MatchGuidance.swift
//  Game Finded
//
//  Pure, view-agnostic logic that answers a first-timer's anxieties on the game
//  detail page — "what do I bring?" (gear checklist) and the booking sheet's
//  "what if I cancel?" (refund timeline) — plus the roster's light social-proof
//  tenure badge. Kept out of the views so it can be unit-tested in isolation.
//

import Foundation

// MARK: - What to bring

/// A gear checklist auto-generated from what we know about the game. Today every
/// game is indoor turf soccer, so the defaults reflect that; the shape leaves room
/// to refine per `Field.surface` / amenities once that data flows through.
enum WhatToBring {
    struct Item: Identifiable, Hashable {
        let systemImage: String
        let title: String
        let subtitle: String
        var id: String { systemImage }
    }

    static func items(for match: Match) -> [Item] {
        [
            Item(systemImage: "shield.lefthalf.filled",
                 title: "Shin guards",
                 subtitle: "Expected for everyone's safety"),
            Item(systemImage: "shoe.2",
                 title: "Turf or flat-soled shoes",
                 subtitle: "No metal studs on indoor turf"),
            Item(systemImage: "drop.fill",
                 title: "Water bottle",
                 subtitle: "No fountains on site"),
            Item(systemImage: "tshirt",
                 title: "A light and a dark shirt",
                 subtitle: "Sides are split on the day")
        ]
    }
}

// MARK: - Refund / cancellation policy

/// A transparent, time-based refund policy derived from kickoff. Display-only —
/// the payment backend doesn't enforce refunds yet — but it sets the expectation
/// up front on the booking sheet, where cancellation ambiguity usually bites.
struct RefundPolicy: Hashable {
    enum Tier: Hashable {
        case full, half, none

        var label: String {
            switch self {
            case .full: "Full credit"
            case .half: "50% credit"
            case .none: "No refund"
            }
        }

        var shortLabel: String {
            switch self {
            case .full: "Full"
            case .half: "50%"
            case .none: "None"
            }
        }

        /// Player-facing summary for the pre-join cost cue, e.g. surfaced on the
        /// detail page so the refund window isn't a surprise at the Join sheet.
        var refundLabel: String {
            switch self {
            case .full: "Full refund"
            case .half: "50% refund"
            case .none: "No refund"
            }
        }
    }

    let kickoff: Date
    /// Full credit applies while `now` is before this (kickoff − 24h).
    let fullUntil: Date
    /// 50% credit applies while `now` is before this (kickoff − 2h).
    let halfUntil: Date

    init(kickoff: Date) {
        self.kickoff = kickoff
        self.fullUntil = kickoff.addingTimeInterval(-24 * 3600)
        self.halfUntil = kickoff.addingTimeInterval(-2 * 3600)
    }

    /// The refund tier that applies at `now`. Boundaries flip on `<`: exactly at a
    /// cutoff you're already in the next (less generous) tier.
    func current(now: Date) -> Tier {
        if now < fullUntil { return .full }
        if now < halfUntil { return .half }
        return .none
    }

    /// The three tiers in order, for rendering the timeline.
    static let orderedTiers: [Tier] = [.full, .half, .none]
}

// MARK: - Tenure (light social proof)

/// Roster social proof that leans on experience rather than skill ratings.
enum Tenure {
    static func isNewcomer(_ gamesPlayed: Int?) -> Bool { (gamesPlayed ?? 0) <= 0 }

    /// "New — say hi" for first-timers, otherwise "N games played".
    static func badge(gamesPlayed: Int?) -> String {
        guard let count = gamesPlayed, count > 0 else { return "New — say hi" }
        return "\(count) game\(count == 1 ? "" : "s") played"
    }
}
