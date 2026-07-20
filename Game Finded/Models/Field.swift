//
//  Field.swift
//  Game Finded
//
//  Facility-side models: a playing field and a recurring availability rule.
//

import Foundation

struct Field: Codable, Identifiable, Hashable {
    let id: UUID
    let facilityId: UUID
    var name: String
    var size: String            // '5v5' | '6v6' | '7v7' | '8v8'
    var surface: String?
    var defaultPrice: Double
    var isActive: Bool          // false takes the field offline without deleting it

    enum CodingKeys: String, CodingKey {
        case id
        case facilityId = "facility_id"
        case name, size, surface
        case defaultPrice = "default_price"
        case isActive = "is_active"
    }
}

struct AvailabilityRule: Codable, Identifiable, Hashable {
    let id: UUID
    let fieldId: UUID
    var weekday: Int            // 0 = Sunday
    var startMinute: Int
    var endMinute: Int
    var slotMinutes: Int
    var price: Double?
    var active: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case fieldId = "field_id"
        case weekday
        case startMinute = "start_minute"
        case endMinute = "end_minute"
        case slotMinutes = "slot_minutes"
        case price, active
    }

    var weekdayName: String {
        Calendar.current.weekdaySymbols[safe: weekday] ?? "Day \(weekday)"
    }

    var timeRange: String {
        "\(Self.format(startMinute))–\(Self.format(endMinute))"
    }

    private static func format(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        var comps = DateComponents(); comps.hour = h; comps.minute = m
        let date = Calendar.current.date(from: comps) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
