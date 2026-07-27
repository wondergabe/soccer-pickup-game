//
//  FacilityManagerAssignment.swift
//  Game Finded
//
//  Admin-only projection of an owner-approved facility assignment.
//

import Foundation

struct FacilityManagerAssignment: Codable, Identifiable, Hashable {
    let facilityId: UUID
    let facilityName: String
    let userId: UUID
    let email: String
    let displayName: String?
    let role: String

    var id: String { "\(facilityId.uuidString):\(userId.uuidString)" }
    var personLabel: String {
        if let displayName {
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return email
    }

    enum CodingKeys: String, CodingKey {
        case facilityId = "facility_id"
        case facilityName = "facility_name"
        case userId = "user_id"
        case email
        case displayName = "display_name"
        case role
    }
}
