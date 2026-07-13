//
//  HostApplication.swift
//  Game Finded
//
//  A player's request to become a host, reviewed by an admin.
//

import Foundation

struct HostApplication: Codable, Identifiable, Hashable {
    let id: UUID
    let userId: UUID
    let message: String?
    let status: String        // "pending" | "approved" | "rejected"
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case userId = "user_id"
        case message
        case status
        case createdAt = "created_at"
    }
}
