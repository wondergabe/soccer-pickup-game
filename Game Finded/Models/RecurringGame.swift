//
//  RecurringGame.swift
//  Game Finded
//
//  Manager-facing projections for demand-backed weekly games. These are populated
//  only by Supabase RPC responses; no facility, host, or customer data is bundled
//  with the app.
//

import Foundation

/// A repeat high-fill game the server has determined is safe to offer weekly.
struct ResidencyCandidate: Codable, Hashable, Identifiable {
    let hostId: UUID
    let hostName: String?
    let fieldId: UUID
    let fieldName: String
    let weekday: Int
    let startMinute: Int
    let durationMinutes: Int
    let playerCap: Int
    let streakLength: Int
    let avgFill: Double
    let netRevenueCents: Int
    let sourceMatchId: UUID

    var id: UUID { sourceMatchId }

    enum CodingKeys: String, CodingKey {
        case hostId = "host_id"
        case hostName = "host_name"
        case fieldId = "field_id"
        case fieldName = "field_name"
        case weekday
        case startMinute = "start_minute"
        case durationMinutes = "duration_minutes"
        case playerCap = "player_cap"
        case streakLength = "streak_length"
        case avgFill = "avg_fill"
        case netRevenueCents = "net_revenue_cents"
        case sourceMatchId = "source_match_id"
    }

    var fillPercent: Int { Int((avgFill * 100).rounded()) }
    var scheduleText: String { RecurringSchedule.label(weekday: weekday, startMinute: startMinute) }
    var revenueText: String { CurrencyFormat.string(cents: netRevenueCents) }
}

/// One active or paused weekly series returned by `list_residencies`.
struct RecurringGameSeries: Codable, Hashable, Identifiable {
    let id: UUID
    let hostName: String?
    let fieldName: String
    let weekday: Int
    let startMinute: Int
    let playerCap: Int
    let status: String
    let nextGameAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case hostName = "host_name"
        case fieldName = "field_name"
        case weekday
        case startMinute = "start_minute"
        case playerCap = "player_cap"
        case status
        case nextGameAt = "next_game_at"
    }

    var scheduleText: String { RecurringSchedule.label(weekday: weekday, startMinute: startMinute) }
    var isPaused: Bool { status == "paused" }

    var nextGameText: String {
        guard let nextGameAt else { return "Next date pending" }
        return "Next \(nextGameAt.formatted(date: .abbreviated, time: .shortened))"
    }
}

private enum RecurringSchedule {
    static func label(weekday: Int, startMinute: Int) -> String {
        let weekdays = Calendar.current.weekdaySymbols
        let day = weekdays.indices.contains(weekday) ? weekdays[weekday] : "Day \(weekday)"
        var components = DateComponents()
        components.hour = startMinute / 60
        components.minute = startMinute % 60
        let date = Calendar.current.date(from: components) ?? Date()
        return "\(day)s at \(date.formatted(date: .omitted, time: .shortened))"
    }
}
