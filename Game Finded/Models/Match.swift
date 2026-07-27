//
//  Match.swift
//  Game Finded
//
//  A hosted game: one host claims an open slot and sets the match parameters.
//  Other players RSVP via `reservations`. We embed the slot (+ facility) and the
//  roster (player id + status + created_at) so we can show counts, waitlist
//  position, and whether the current user is in.
//

import Foundation

/// A roster entry as returned by the embedded `reservations(...)` select.
struct RosterEntry: Codable, Hashable {
    let playerId: UUID
    let status: String        // "confirmed" | "waitlist" | "pending_payment"
    let createdAt: Date?
    let position: PlayerPosition?
    let note: String?         // optional note to the host
    var paymentStatus: String? = nil
    var exemptionReason: String? = nil
    var amountPaidCents: Int? = nil
    /// When a promoted-off-the-waitlist player must pay by before losing the spot;
    /// only present while `status == "pending_payment"`.
    let paymentDeadline: Date?

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id"
        case status
        case createdAt = "created_at"
        case position
        case note
        case paymentDeadline = "payment_deadline"
        case paymentStatus = "payment_status"
        case exemptionReason = "exemption_reason"
        case amountPaidCents = "amount_paid_cents"
    }
}

struct Match: Codable, Identifiable, Hashable {
    let id: UUID
    let slotId: UUID
    /// The host who runs this game. Null for platform/ops-authored ("hostless") games
    /// that no host has claimed yet — decode must tolerate null so the feed keeps
    /// loading when such games exist.
    let hostId: UUID?
    let skillLevel: String     // "all" | "beginner" | "intermediate" | "advanced"
    let genderMix: String      // "coed" | "mens" | "womens"
    let playerCap: Int
    let minPlayers: Int        // 0 = no minimum
    let description: String?
    let status: String         // "open" | "full" | "cancelled"
    /// Immutable, server-owned all-in retail amount in integer cents. A missing
    /// value is unavailable—not free—and must never fall back to slot wholesale.
    var pricePerPlayerCents: Int? = nil
    var pricingSnapshotId: UUID? = nil
    var pricingVersion: Int? = nil
    var pricingPromotionLabel: String? = nil
    let slot: Slot?
    let reservations: [RosterEntry]

    enum CodingKeys: String, CodingKey {
        case id
        case slotId = "slot_id"
        case hostId = "host_id"
        case skillLevel = "skill_level"
        case genderMix = "gender_mix"
        case playerCap = "player_cap"
        case minPlayers = "min_players"
        case description
        case status
        case pricePerPlayerCents = "price_per_player_cents"
        case pricingSnapshotId = "pricing_snapshot_id"
        case pricingVersion = "pricing_version"
        case pricingPromotionLabel = "pricing_promotion_label"
        case slot
        case reservations
    }

    // MARK: - Roster math (confirmed vs pending-payment vs waitlist)

    var confirmed: [RosterEntry] { reservations.filter { $0.status == "confirmed" } }
    /// Players promoted off the waitlist who haven't paid yet — they hold their spot
    /// (occupy capacity) until their payment deadline passes.
    var pendingPayment: [RosterEntry] { reservations.filter { $0.status == "pending_payment" } }
    /// Everyone taking up a seat: confirmed + pending-payment. Drives capacity.
    var occupied: [RosterEntry] { reservations.filter { $0.status == "confirmed" || $0.status == "pending_payment" } }

    var joinedCount: Int { confirmed.count }
    var occupiedCount: Int { occupied.count }
    var waitlistCount: Int { reservations.filter { $0.status == "waitlist" }.count }
    /// Capacity counts pending-payment holds, so a promoted-but-unpaid seat isn't
    /// double-sold while the player still has time to pay.
    var spotsLeft: Int { max(0, playerCap - occupiedCount) }
    var isFull: Bool { occupiedCount >= playerCap }

    /// Whether enough players have confirmed for the game to actually run.
    var meetsMinimum: Bool { minPlayers <= 0 || joinedCount >= minPlayers }
    var playersUntilMinimum: Int { max(0, minPlayers - joinedCount) }

    // MARK: - Join fee

    /// The exact retail price represented in dollars for SwiftUI formatting.
    var perHeadFee: Decimal { Decimal(pricePerPlayerCents ?? 0) / 100 }

    /// True when joining this game costs money (drives the Apple Pay path).
    var isPaid: Bool { hasAuthoritativePrice && (pricePerPlayerCents ?? 0) > 0 }

    /// Every player-joinable game requires a positive, versioned server quote.
    var hasAuthoritativePrice: Bool {
        (pricePerPlayerCents ?? 0) > 0 && pricingSnapshotId != nil && (pricingVersion ?? 0) > 0
    }

    /// The same all-in label is reused by feed, detail, join, and checkout copy.
    var priceAmountText: String {
        guard hasAuthoritativePrice, let cents = pricePerPlayerCents else { return "Price unavailable" }
        return CurrencyFormat.string(cents: cents)
    }

    var perHeadFeeText: String {
        guard hasAuthoritativePrice else { return "Price unavailable" }
        return "\(priceAmountText) total"
    }

    func myStatus(_ userId: UUID?) -> String? {
        guard let userId else { return nil }
        return reservations.first { $0.playerId == userId }?.status
    }

    func isJoined(by userId: UUID?) -> Bool { myStatus(userId) != nil }
    func isConfirmed(by userId: UUID?) -> Bool { myStatus(userId) == "confirmed" }
    func isWaitlisted(by userId: UUID?) -> Bool { myStatus(userId) == "waitlist" }
    func isPendingPayment(by userId: UUID?) -> Bool { myStatus(userId) == "pending_payment" }
    func isHosted(by userId: UUID?) -> Bool {
        guard let userId, let hostId else { return false }
        return hostId == userId
    }

    /// The user's own roster entry, if any.
    func reservation(of userId: UUID?) -> RosterEntry? {
        guard let userId else { return nil }
        return reservations.first { $0.playerId == userId }
    }

    /// When the user joined this game — the anchor for the grace-window undo.
    func joinedAt(of userId: UUID?) -> Date? { reservation(of: userId)?.createdAt }

    /// The pay-by deadline if the user holds a promoted, unpaid spot; else nil.
    func claimDeadline(for userId: UUID?) -> Date? {
        guard isPendingPayment(by: userId) else { return nil }
        return reservation(of: userId)?.paymentDeadline
    }

    /// Whether the user is still inside the 10-minute "changed my mind" grace window
    /// (joined ≤10 min ago and kickoff >24h away), where leaving is a full-refund undo.
    /// Mirrors the server's GRACE tier so the UI can offer the undo affordance.
    func isInGraceWindow(for userId: UUID?, now: Date = Date()) -> Bool {
        guard let joined = joinedAt(of: userId), let start = slot?.startTime else { return false }
        return now.timeIntervalSince(joined) <= 600 && start.timeIntervalSince(now) > 24 * 3600
    }

    /// 1-based waitlist position for the given user, or nil if not waitlisted.
    func waitlistPosition(of userId: UUID?) -> Int? {
        guard let userId else { return nil }
        let ordered = reservations
            .filter { $0.status == "waitlist" }
            .sorted { ($0.createdAt ?? .distantFuture) < ($1.createdAt ?? .distantFuture) }
        guard let index = ordered.firstIndex(where: { $0.playerId == userId }) else { return nil }
        return index + 1
    }

    // MARK: - Display labels

    var skillLabel: String {
        switch skillLevel {
        case "beginner": "Beginner"
        case "intermediate": "Intermediate"
        case "advanced": "Advanced"
        default: "All levels"
        }
    }

    var genderLabel: String {
        switch genderMix {
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Co-ed"
        }
    }

    /// The friendly, non-judgmental framing of this game (see `Vibe`).
    var vibe: Vibe { Vibe(skillLevel: skillLevel) }
}

/// A change in the current user's roster standing between two loads. Pure and
/// view-agnostic so the realtime diff can be unit-tested in isolation.
enum RosterPromotion: Equatable {
    /// waitlist → pending_payment: a spot opened; the player must claim + pay by the
    /// deadline. Fires the claim banner + notification.
    case promotedToClaim(matchId: UUID, deadline: Date?)
    /// pending_payment → confirmed: the claim payment landed. This is the celebration.
    case claimConfirmed(matchId: UUID)

    /// Diffs the current user's per-match status between a previous and current load,
    /// emitting one event per meaningful promotion. Leaves / unchanged / brand-new
    /// joins produce nothing.
    static func events(previous: [Match], current: [Match], userId: UUID?) -> [RosterPromotion] {
        guard let userId else { return [] }
        let previousStatus = Dictionary(
            previous.compactMap { match -> (UUID, String)? in
                guard let status = match.myStatus(userId) else { return nil }
                return (match.id, status)
            },
            uniquingKeysWith: { first, _ in first }
        )

        var events: [RosterPromotion] = []
        for match in current {
            guard let newStatus = match.myStatus(userId) else { continue }
            switch (previousStatus[match.id], newStatus) {
            case ("waitlist", "pending_payment"):
                events.append(.promotedToClaim(matchId: match.id, deadline: match.claimDeadline(for: userId)))
            case ("pending_payment", "confirmed"):
                events.append(.claimConfirmed(matchId: match.id))
            default:
                break
            }
        }
        return events
    }
}

/// How competitive a game feels, framed to be welcoming rather than gatekeeping.
/// We never surface skill tiers or ratings to players; every stored `skill_level`
/// collapses into one of three vibes, and hosts pick a vibe (not a skill level).
enum Vibe: String, CaseIterable, Identifiable {
    case allLevels
    case casual
    case competitive

    var id: String { rawValue }

    /// The value written to `matches.skill_level` when a host picks this vibe. Mapped
    /// onto the existing stored values so no schema change is needed.
    var storedSkillLevel: String {
        switch self {
        case .allLevels:   "all"
        case .casual:      "beginner"
        case .competitive: "advanced"
        }
    }

    /// Short label for pickers and filter menus.
    var title: String {
        switch self {
        case .allLevels:   "All levels"
        case .casual:      "Casual"
        case .competitive: "Competitive"
        }
    }

    /// Warm, invitational copy for cards and the detail page — never a requirement.
    var chipLabel: String {
        switch self {
        case .allLevels:   "All levels welcome"
        case .casual:      "Casual & social"
        case .competitive: "Competitive"
        }
    }

    /// Buckets a stored skill level into a vibe. Legacy "intermediate" reads as casual.
    init(skillLevel: String) {
        switch skillLevel {
        case "advanced":               self = .competitive
        case "beginner", "intermediate": self = .casual
        default:                        self = .allLevels
        }
    }
}
