//
//  FieldBlackout.swift
//  Game Finded
//
//  A window during which a field is closed; slot generation skips any slot that
//  overlaps a blackout.
//

import Foundation

struct FieldBlackout: Codable, Identifiable, Hashable {
    let id: UUID
    let fieldId: UUID
    let startsAt: Date
    let endsAt: Date
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case id
        case fieldId = "field_id"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case reason
    }

    var rangeText: String {
        let start = startsAt.formatted(date: .abbreviated, time: .shortened)
        let end = endsAt.formatted(date: .omitted, time: .shortened)
        return "\(start) – \(end)"
    }
}
