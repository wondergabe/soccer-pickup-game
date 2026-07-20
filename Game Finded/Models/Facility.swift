//
//  Facility.swift
//  Game Finded
//
//  A partner indoor sports facility. Read-only in the app for now — facilities
//  are managed in the Supabase dashboard. Matches the `facilities` table; extra
//  columns (latitude, longitude, created_at) are simply ignored when decoding.
//

import Foundation

/// Publish lifecycle of a facility, mirroring the `facility_status` Postgres enum.
/// Only `.active` facilities surface in player discovery.
enum FacilityStatus: String, Codable, Hashable, CaseIterable {
    case draft
    case active
    case archived
}

struct Facility: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let address: String?
    let city: String?
    let latitude: Double?
    let longitude: Double?
    let contactPhone: String?
    let photoURL: String?
    /// Draft until a manager publishes it; backfilled to `.active` for pre-existing
    /// facilities. Always present (the column is NOT NULL in the DB).
    let status: FacilityStatus
    // "Getting there" context — all optional so a facility that predates these
    // columns still decodes; the detail view hides whatever isn't set.
    let entrancePhotoURL: String?
    let gateCode: String?
    let parkingLatitude: Double?
    let parkingLongitude: Double?
    let parkingNote: String?
    /// IANA timezone used to bucket the operator utilization heatmap into local
    /// hours. NOT NULL in the DB (defaults to `America/New_York`); optional-with-
    /// default here so rows/fixtures that predate the column still decode and
    /// construct unchanged. Editable via the facility update path.
    var timezone: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, address, city, latitude, longitude, status, timezone
        case contactPhone = "contact_phone"
        case photoURL = "photo_url"
        case entrancePhotoURL = "entrance_photo_url"
        case gateCode = "gate_code"
        case parkingLatitude = "parking_latitude"
        case parkingLongitude = "parking_longitude"
        case parkingNote = "parking_note"
    }
}
