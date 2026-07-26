//
//  LegalLifecycle.swift
//  Game Finded
//
//  Account-deletion request models.
//

import Foundation

enum AccountDeletionStatus: String, Codable, CaseIterable {
    case pendingReview = "pending_review"
    case reservationsRequireResolution = "reservations_require_resolution"
    case processing
    case completed
    case declined

    var title: String {
        switch self {
        case .pendingReview: "Pending review"
        case .reservationsRequireResolution: "Bookings need attention"
        case .processing: "Deletion in progress"
        case .completed: "Completed"
        case .declined: "Could not complete"
        }
    }
}

struct AccountDeletionPolicy: Codable, Equatable {
    let deletionSummary: String
    let retentionSummary: String
    let reservationSummary: String
    let completionTiming: String

    enum CodingKeys: String, CodingKey {
        case deletionSummary = "deletion_summary"
        case retentionSummary = "retention_summary"
        case reservationSummary = "reservation_summary"
        case completionTiming = "completion_timing"
    }
}

struct AccountDeletionRequest: Codable, Identifiable, Equatable {
    let id: UUID
    let status: AccountDeletionStatus
    let requestedAt: Date
    let updatedAt: Date
    let userVisibleStatus: String

    enum CodingKeys: String, CodingKey {
        case id
        case status
        case requestedAt = "requested_at"
        case updatedAt = "updated_at"
        case userVisibleStatus = "user_visible_status"
    }
}
