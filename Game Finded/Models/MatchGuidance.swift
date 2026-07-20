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

// MARK: - Field surface

/// The playing surface a game is on, distilled from the field's free-text `surface`
/// string (operators type it in the portal — "turf", "Turf", "Artificial Grass", …)
/// into the few categories that actually change what footwear you bring. Unknown or
/// missing surfaces fall back to `.turf`, since the current fleet is all indoor turf.
/// Pure + keyword-driven so new phrasings slot in without touching the views.
/// `nonisolated` so this pure value type is usable (and comparable) from any context.
nonisolated enum FieldSurface: Equatable {
    case turf           // indoor / artificial turf (incl. artificial grass) — turf shoes or flats
    case naturalGrass   // real grass — molded firm-ground studs
    case court          // hard indoor court / futsal — flat non-marking soles

    /// Categorize a raw surface string. Order matters: "turf"/"artificial" are checked
    /// before a bare "grass" so "Artificial Grass" reads as turf, not natural grass.
    init(raw: String?) {
        let s = (raw ?? "").lowercased()
        if s.contains("turf") || s.contains("artificial") || s.contains("astro")
            || s.contains("3g") || s.contains("4g") || s.contains("5g") {
            self = .turf
        } else if s.contains("futsal") || s.contains("court") || s.contains("hardwood")
            || s.contains("wood") || s.contains("gym") || s.contains("hard") {
            self = .court
        } else if s.contains("grass") || s.contains("natural") {
            self = .naturalGrass
        } else {
            self = .turf   // safe default — assume indoor turf when we don't know
        }
    }

    /// Convenience for a match (reads the embedded field surface).
    init(match: Match) { self.init(raw: match.slot?.surface) }

    /// The footwear checklist item tailored to this surface — the "cleat type" cue.
    var footwear: WhatToBring.Item {
        switch self {
        case .turf:
            WhatToBring.Item(systemImage: "shoe.2",
                             title: "Turf shoes or flats",
                             subtitle: "Turf (TF) or flat soles grip best — no metal studs.")
        case .naturalGrass:
            WhatToBring.Item(systemImage: "shoe.2",
                             title: "Firm-ground cleats",
                             subtitle: "Molded studs (FG) dig into grass — skip turf shoes.")
        case .court:
            WhatToBring.Item(systemImage: "shoe.2",
                             title: "Flat court shoes",
                             subtitle: "Non-marking flat soles only — no studs or turf shoes.")
        }
    }

    /// Extra surface-specific heads-ups beyond footwear — the little things that
    /// separate a first-timer from a regular on *this* kind of pitch. One strong tip
    /// per surface keeps the checklist useful without bloating it.
    var extras: [WhatToBring.Item] {
        switch self {
        case .turf:
            [WhatToBring.Item(systemImage: "bandage.fill",
                              title: "Long socks or leggings",
                              subtitle: "Turf burn is real — cover your shins and knees.")]
        case .naturalGrass:
            [WhatToBring.Item(systemImage: "cloud.sun.fill",
                              title: "Dress for the weather",
                              subtitle: "It's outdoors — check the forecast; bring sunscreen or a layer.")]
        case .court:
            [WhatToBring.Item(systemImage: "soccerball",
                              title: "Expect a futsal ball",
                              subtitle: "Smaller and low-bounce — keep your touches tight to the floor.")]
        }
    }
}

// MARK: - What to bring

/// A gear checklist auto-generated from what we know about the game. Footwear is
/// tailored to the field's surface (see `FieldSurface`); the rest are the universals
/// every indoor pickup game expects.
enum WhatToBring {
    struct Item: Identifiable, Hashable {
        let systemImage: String
        let title: String
        let subtitle: String
        var id: String { systemImage }
    }

    static func items(for match: Match) -> [Item] {
        let surface = FieldSurface(match: match)
        return [
            Item(systemImage: "shield.lefthalf.filled",
                 title: "Shin guards",
                 subtitle: "Expected for everyone's safety"),
            surface.footwear
        ]
        + surface.extras
        + [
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
