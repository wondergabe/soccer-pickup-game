//
//  Slot.swift
//  Game Finded
//
//  An unbooked field slot a facility has opened up. In a later step a user will
//  "host" a game by claiming a slot; for now we just list open ones. The
//  `facility` property is populated via a PostgREST embedded select.
//

import Foundation

struct Slot: Codable, Identifiable, Hashable {
    let id: UUID
    let facilityId: UUID
    let startTime: Date
    let endTime: Date
    let fieldSize: String      // e.g. "5v5", "6v6", "7v7"
    let basePrice: Double      // total field fee in USD (precise money handling comes with payments)
    let status: String         // "open" | "claimed" | "cancelled"
    let facility: Facility?    // embedded via `facility:facilities(*)`

    enum CodingKeys: String, CodingKey {
        case id
        case facilityId = "facility_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case fieldSize = "field_size"
        case basePrice = "base_price"
        case status
        case facility
    }
}
