//
//  HealthAuthorizationService.swift
//  Game Finded
//
//  Small, testable boundary around HealthKit authorization and the local marker
//  that remembers when the player completed Apple's permission flow.
//

import Foundation
import HealthKit

// MARK: - Local connection marker

nonisolated protocol HealthConnectionStoring {
    var hasCompletedAuthorizationRequest: Bool { get }
    func markAuthorizationRequestCompleted()
}

nonisolated struct UserDefaultsHealthConnectionStore: HealthConnectionStoring {
    /// Version this key when the requested Health data-type set changes so existing
    /// players can be offered Apple's sheet for any newly added types.
    private static let completedKey = "health.authorization.completed.v1"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasCompletedAuthorizationRequest: Bool {
        defaults.bool(forKey: Self.completedKey)
    }

    func markAuthorizationRequestCompleted() {
        defaults.set(true, forKey: Self.completedKey)
    }
}

// MARK: - HealthKit authorization

nonisolated protocol HealthAuthorizationServicing {
    func requestAuthorization(readTypes: Set<HKObjectType>) async throws
    func requestStatusForAuthorization(
        readTypes: Set<HKObjectType>
    ) async throws -> HKAuthorizationRequestStatus
}

nonisolated struct HealthAuthorizationService: HealthAuthorizationServicing {
    let store: HKHealthStore

    func requestAuthorization(readTypes: Set<HKObjectType>) async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    func requestStatusForAuthorization(
        readTypes: Set<HKObjectType>
    ) async throws -> HKAuthorizationRequestStatus {
        try await withCheckedThrowingContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: readTypes) { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status)
                }
            }
        }
    }
}
