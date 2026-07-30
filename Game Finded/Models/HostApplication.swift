//
//  HostApplication.swift
//  Game Finded
//
//  A player's server-validated host application and review status.
//

import Foundation

struct HostApplication: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let message: String?        // free-text experience pitch
    let status: String          // "pending" | "approved" | "rejected"
    let createdAt: Date?

    // Structured applicant details (added alongside the requirements flow). All
    // optional so pre-migration rows — and the older single-message applications —
    // still decode cleanly.
    var phone: String? = nil
    var city: String? = nil
    var postalCode: String? = nil
    var intendedFrequency: String? = nil
    var isAdult: Bool? = nil
    var agreedConduct: Bool? = nil
    var agreedLiability: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case message
        case status
        case createdAt = "created_at"
        case phone
        case city
        case postalCode = "postal_code"
        case intendedFrequency = "intended_frequency"
        case isAdult = "is_adult"
        case agreedConduct = "agreed_conduct"
        case agreedLiability = "agreed_liability"
    }
}
