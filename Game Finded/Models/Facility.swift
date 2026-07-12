//
//  Facility.swift
//  Game Finded
//
//  A partner indoor sports facility. Read-only in the app for now — facilities
//  are managed in the Supabase dashboard. Matches the `facilities` table; extra
//  columns (latitude, longitude, created_at) are simply ignored when decoding.
//

import Foundation

struct Facility: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let address: String?
    let city: String?
    let latitude: Double?
    let longitude: Double?
    let contactPhone: String?
    let photoURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name, address, city, latitude, longitude
        case contactPhone = "contact_phone"
        case photoURL = "photo_url"
    }
}
