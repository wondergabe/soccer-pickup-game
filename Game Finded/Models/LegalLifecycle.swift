//
//  LegalLifecycle.swift
//  Game Finded
//
//  Player-facing account-deletion policy.
//

import Foundation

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
