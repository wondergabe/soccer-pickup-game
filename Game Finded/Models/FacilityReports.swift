//
//  FacilityReports.swift
//  Game Finded
//
//  Read-only facility-operator reporting models. These mirror the row shapes of
//  the SECURITY DEFINER reporting RPCs — `facility_dashboard`,
//  `facility_earnings_summary`, and `facility_utilization` — that the shared
//  Supabase backend exposes to facility managers (the same data the getkickr.com
//  portal reads). General facility configuration stays in the portal; the app has
//  only a narrow recurring-game approval action. Money arrives as integer cents
//  (bigint); fill rate as a 0–1 numeric.
//

import Foundation

// MARK: - FacilityDashboard

/// One row of at-a-glance operator metrics, from `facility_dashboard(p_facility_id)`.
struct FacilityDashboard: Codable, Hashable {
    /// Open slots at the facility with a future start time.
    let upcomingOpenSlots: Int
    /// Non-cancelled matches kicking off in the future.
    let claimedMatchesUpcoming: Int
    /// Confirmed reservations on non-cancelled matches played in the last 7 days.
    let confirmedPlayers7d: Int
    /// confirmedPlayers7d / total player_cap of those trailing-7-day matches (0–1).
    let fillRate7d: Double

    enum CodingKeys: String, CodingKey {
        case upcomingOpenSlots = "upcoming_open_slots"
        case claimedMatchesUpcoming = "claimed_matches_upcoming"
        case confirmedPlayers7d = "confirmed_players_7d"
        case fillRate7d = "fill_rate_7d"
    }

    /// Fill rate as a whole percent for display (0.8123 → 81).
    var fillRatePercent: Int { Int((fillRate7d * 100).rounded()) }
}

// MARK: - Player sales reporting

/// A single row of player-sales period metrics, from
/// `facility_earnings_summary(p_facility_id, p_period)`. `grossCents` is already
/// net of refunds in the window; `refundedCents` is shown separately for context.
/// These values are not Facility compensation, an invoice balance, or a payout.
struct FacilityEarnings: Codable, Hashable {
    /// Start of the trailing window (period end is "now").
    let periodStart: Date
    /// Succeeded payments net of refunds in the window.
    let grossCents: Int
    /// Refunds recorded on those succeeded payments.
    let refundedCents: Int
    /// Distinct live (non-cancelled) matches that started in the window.
    let gamesRun: Int
    /// Distinct players with a confirmed reservation on those matches.
    let playersServed: Int
    /// Gross attributed to off-peak (not `is_peak_hour`) slots.
    let recoveredOffpeakCents: Int
    /// Base price of past slots that never converted (dead inventory).
    let unsoldCents: Int

    enum CodingKeys: String, CodingKey {
        case periodStart = "period_start"
        case grossCents = "gross_cents"
        case refundedCents = "refunded_cents"
        case gamesRun = "games_run"
        case playersServed = "players_served"
        case recoveredOffpeakCents = "recovered_offpeak_cents"
        case unsoldCents = "unsold_cents"
    }

    var grossText: String { CurrencyFormat.string(cents: grossCents) }
    var refundedText: String { CurrencyFormat.string(cents: refundedCents) }
    var recoveredOffpeakText: String { CurrencyFormat.string(cents: recoveredOffpeakCents) }
    var unsoldText: String { CurrencyFormat.string(cents: unsoldCents) }
}

// MARK: - FacilityUtilizationBucket

/// One hour-of-week bucket per field over the trailing window, from
/// `facility_utilization(p_facility_id, p_weeks)`. `dow` is 0=Sun…6=Sat and
/// `hourStart` is the field-local start hour (0–23).
struct FacilityUtilizationBucket: Codable, Hashable, Identifiable {
    let fieldId: UUID
    let fieldName: String
    let dow: Int
    let hourStart: Int
    /// Slots that started in the window in this bucket.
    let slotCount: Int
    /// Slots with a live (non-cancelled) match.
    let claimedCount: Int
    /// Slots whose live match reached min_players.
    let filledCount: Int
    /// Slots whose live match sold out.
    let selloutCount: Int
    /// Succeeded payments net of refunds attributed here.
    let grossCents: Int
    /// Base price of unclaimed slots — money left on the table this hour.
    let unsoldCents: Int

    enum CodingKeys: String, CodingKey {
        case fieldId = "field_id"
        case fieldName = "field_name"
        case dow
        case hourStart = "hour_start"
        case slotCount = "slot_count"
        case claimedCount = "claimed_count"
        case filledCount = "filled_count"
        case selloutCount = "sellout_count"
        case grossCents = "gross_cents"
        case unsoldCents = "unsold_cents"
    }

    /// Stable identity for a (field, weekday, hour) cell within one response.
    var id: String { "\(fieldId.uuidString)-\(dow)-\(hourStart)" }

    /// A "dead hour" is a bucket that offered slots but claimed none of them.
    var isDeadHour: Bool { slotCount > 0 && claimedCount == 0 }

    /// "Tue 8 PM" — short weekday plus 12-hour label for the local start hour.
    var weekdayHourLabel: String { "\(Self.shortWeekday(dow)) \(Self.hourLabel(hourStart))" }

    private static func shortWeekday(_ dow: Int) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols   // [Sun … Sat]
        return symbols.indices.contains(dow) ? symbols[dow] : "Day \(dow)"
    }

    private static func hourLabel(_ hour: Int) -> String {
        var comps = DateComponents(); comps.hour = hour
        let date = Calendar.current.date(from: comps) ?? Date()
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("j")   // locale-aware hour, e.g. "8 PM" / "20"
        return f.string(from: date)
    }
}

// MARK: - FacilityUtilizationSummary

/// Aggregates a facility's utilization buckets into the handful of numbers the
/// dashboard shows, plus the worst "dead hours" to surface. Pure derivation over
/// the RPC rows — no I/O.
struct FacilityUtilizationSummary: Hashable {
    let totalSlots: Int
    let claimedSlots: Int
    let filledSlots: Int
    let selloutSlots: Int
    let grossCents: Int
    let unsoldCents: Int
    /// Worst unclaimed hours, richest-unsold first, capped for display.
    let topDeadHours: [FacilityUtilizationBucket]

    init(buckets: [FacilityUtilizationBucket], deadHourLimit: Int = 5) {
        totalSlots   = buckets.reduce(0) { $0 + $1.slotCount }
        claimedSlots = buckets.reduce(0) { $0 + $1.claimedCount }
        filledSlots  = buckets.reduce(0) { $0 + $1.filledCount }
        selloutSlots = buckets.reduce(0) { $0 + $1.selloutCount }
        grossCents   = buckets.reduce(0) { $0 + $1.grossCents }
        unsoldCents  = buckets.reduce(0) { $0 + $1.unsoldCents }
        topDeadHours = buckets
            .filter(\.isDeadHour)
            .sorted { $0.unsoldCents > $1.unsoldCents }
            .prefix(deadHourLimit)
            .map { $0 }
    }

    /// Share of offered slots that got claimed (0–1); 0 when nothing was offered.
    var claimRate: Double { totalSlots > 0 ? Double(claimedSlots) / Double(totalSlots) : 0 }
    var claimRatePercent: Int { Int((claimRate * 100).rounded()) }
    var grossText: String { CurrencyFormat.string(cents: grossCents) }
    var unsoldText: String { CurrencyFormat.string(cents: unsoldCents) }
    var hasData: Bool { totalSlots > 0 }
}
