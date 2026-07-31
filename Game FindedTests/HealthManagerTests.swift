//
//  HealthManagerTests.swift
//  Game FindedTests
//
//  Verifies weekly Health distance selection/conversion and that completing
//  Apple Health setup survives recreation of the in-memory manager.
//

import Testing
import Foundation
import HealthKit
@testable import Game_Finded

@MainActor
struct HealthManagerTests {
    @Test func weeklyDistanceUsesMiles() {
        let miles = HealthDistance.miles(fromMeters: 6_437.376)

        #expect(abs(miles - 4) < 0.000_001)
    }

    @Test func intervalDistanceFillsMissingWorkoutDistance() {
        let meters = HealthDistance.bestAvailableMeters(
            workoutMeters: nil,
            intervalMeters: 3_218.688
        )

        #expect(meters == 3_218.688)
    }

    @Test func intervalDistanceReplacesEmptyWorkoutDistance() {
        let meters = HealthDistance.bestAvailableMeters(
            workoutMeters: 0,
            intervalMeters: 1_609.344
        )

        #expect(meters == 1_609.344)
    }

    @Test func workoutDistanceWinsWhenBothSourcesAreAvailable() {
        let meters = HealthDistance.bestAvailableMeters(
            workoutMeters: 4_000,
            intervalMeters: 4_250
        )

        #expect(meters == 4_000)
    }

    @Test func restoresCompletedHealthConnectionOnRelaunch() {
        let connectionStore = MemoryHealthConnectionStore(hasCompletedAuthorizationRequest: true)

        let manager = HealthManager(
            connectionStore: connectionStore,
            healthDataAvailable: true
        )

        #expect(manager.status == .connected)
    }

    @Test func remainsDisconnectedBeforeHealthSetupCompletes() {
        let manager = HealthManager(
            connectionStore: MemoryHealthConnectionStore(),
            healthDataAvailable: true
        )

        #expect(manager.status == .notConnected)
    }

    @Test func unavailableDeviceOverridesRememberedConnection() {
        let connectionStore = MemoryHealthConnectionStore(hasCompletedAuthorizationRequest: true)

        let manager = HealthManager(
            connectionStore: connectionStore,
            healthDataAvailable: false
        )

        #expect(manager.status == .unavailable)
    }

    @Test func restoresAnExistingSystemAuthorizationDuringMigration() async {
        let connectionStore = MemoryHealthConnectionStore()
        let authorization = MockHealthAuthorizationService(requestStatus: .unnecessary)
        let manager = HealthManager(
            connectionStore: connectionStore,
            healthDataAvailable: true,
            authorizationService: authorization
        )

        await manager.restoreConnection()

        #expect(manager.status == .connected)
        #expect(connectionStore.hasCompletedAuthorizationRequest)
    }

    @Test func firstTimeUserStillSeesConnectAction() async {
        let connectionStore = MemoryHealthConnectionStore()
        let authorization = MockHealthAuthorizationService(requestStatus: .shouldRequest)
        let manager = HealthManager(
            connectionStore: connectionStore,
            healthDataAvailable: true,
            authorizationService: authorization
        )

        await manager.restoreConnection()

        #expect(manager.status == .notConnected)
        #expect(connectionStore.hasCompletedAuthorizationRequest == false)
    }

    @Test func postGameHealthReaderSharesRememberedConnection() {
        let service = HealthSessionService(
            connectionStore: MemoryHealthConnectionStore(
                hasCompletedAuthorizationRequest: true
            )
        )

        #expect(service.authorizationRequested)
    }

    @Test func postGameHealthReaderMigratesExistingSystemAuthorization() async {
        let connectionStore = MemoryHealthConnectionStore()
        let service = HealthSessionService(
            connectionStore: connectionStore,
            authorizationService: MockHealthAuthorizationService(
                requestStatus: .unnecessary
            )
        )

        await service.restoreAuthorizationState()

        #expect(service.authorizationRequested)
    }

    @Test func userDefaultsMarkerSurvivesStoreRecreation() throws {
        let suiteName = "HealthManagerTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let firstStore = UserDefaultsHealthConnectionStore(defaults: defaults)

        firstStore.markAuthorizationRequestCompleted()
        let recreatedStore = UserDefaultsHealthConnectionStore(defaults: defaults)

        #expect(recreatedStore.hasCompletedAuthorizationRequest)
    }
}

private nonisolated final class MemoryHealthConnectionStore: HealthConnectionStoring {
    var hasCompletedAuthorizationRequest: Bool

    init(hasCompletedAuthorizationRequest: Bool = false) {
        self.hasCompletedAuthorizationRequest = hasCompletedAuthorizationRequest
    }

    func markAuthorizationRequestCompleted() {
        hasCompletedAuthorizationRequest = true
    }
}

private nonisolated final class MockHealthAuthorizationService: HealthAuthorizationServicing {
    let requestStatus: HKAuthorizationRequestStatus

    init(requestStatus: HKAuthorizationRequestStatus) {
        self.requestStatus = requestStatus
    }

    func requestAuthorization(readTypes: Set<HKObjectType>) async throws {}

    func requestStatusForAuthorization(
        readTypes: Set<HKObjectType>
    ) async throws -> HKAuthorizationRequestStatus {
        requestStatus
    }
}
