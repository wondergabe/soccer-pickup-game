//
//  HealthManager.swift
//  Game Finded
//
//  Reads soccer-relevant metrics from Apple Health (HealthKit). Because both the
//  Apple Watch and Oura sync into Apple Health, this single integration surfaces
//  data from either. Read-only — we never write to Health.
//
//  Requires: the HealthKit capability on the target and an
//  NSHealthShareUsageDescription string in the app's Info.
//

import Foundation
import Observation
import HealthKit

struct HealthSummary: Equatable {
    var soccerSessions: Int
    var activeCalories: Int
    var distanceMiles: Double
    var restingHR: Double?
    var stepsToday: Int
}

/// Pure distance rules shared by the HealthKit reader and its regression tests.
nonisolated enum HealthDistance {
    private static let metersPerMile = 1_609.344

    static func miles(fromMeters meters: Double) -> Double {
        meters / metersPerMile
    }

    /// Prefer the workout's own aggregate. Some workout sources omit it (or publish
    /// zero) while still writing walking/running samples during the session.
    static func bestAvailableMeters(
        workoutMeters: Double?,
        intervalMeters: Double?
    ) -> Double {
        if let workoutMeters, workoutMeters > 0 {
            return workoutMeters
        }
        return max(intervalMeters ?? 0, 0)
    }
}

@MainActor
@Observable
final class HealthManager {

    enum Status: Equatable {
        case unavailable      // device has no Health data (e.g. iPad)
        case notConnected
        case connected
    }

    private(set) var status: Status
    private(set) var summary: HealthSummary?
    private(set) var isRefreshing = false
    private(set) var lastUpdated: Date?
    /// Set when the Health read-permission string is missing from Info (setup issue).
    private(set) var setupIssue = false

    nonisolated private let store: HKHealthStore
    private let connectionStore: HealthConnectionStoring
    private let authorizationService: HealthAuthorizationServicing

    init(
        connectionStore: HealthConnectionStoring = UserDefaultsHealthConnectionStore(),
        healthDataAvailable: Bool = HKHealthStore.isHealthDataAvailable(),
        authorizationService: HealthAuthorizationServicing? = nil
    ) {
        let healthStore = HKHealthStore()
        store = healthStore
        self.connectionStore = connectionStore
        self.authorizationService = authorizationService
            ?? HealthAuthorizationService(store: healthStore)

        if !healthDataAvailable {
            status = .unavailable
        } else if connectionStore.hasCompletedAuthorizationRequest {
            status = .connected
        } else {
            status = .notConnected
        }
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.stepCount)
        ]
    }

    /// Prompts for Health access, then loads the summary.
    func connect() async {
        guard status != .unavailable else { return }
        // HealthKit read authorization hard-crashes if this Info string is absent,
        // so we check first and surface a setup message instead.
        guard Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") != nil else {
            setupIssue = true
            return
        }
        setupIssue = false
        do {
            try await authorizationService.requestAuthorization(readTypes: readTypes)
            connectionStore.markAuthorizationRequestCompleted()
            status = .connected
            Haptics.success()
            await refresh()
        } catch {
            // Authorization failed (e.g. missing entitlement); stay disconnected.
            status = .notConnected
        }
    }

    /// Restores the connected presentation without showing Apple's permission sheet.
    ///
    /// HealthKit keeps the actual permission choice across launches but, for privacy,
    /// does not expose read authorization as granted/denied. The local marker records
    /// that the flow completed. `getRequestStatusForAuthorization` supplies a one-time
    /// migration path for players who connected before that marker existed.
    func restoreConnection() async {
        guard status != .unavailable, status != .connected else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") != nil else {
            setupIssue = true
            return
        }

        do {
            let requestStatus = try await authorizationService.requestStatusForAuthorization(
                readTypes: readTypes
            )
            guard requestStatus == .unnecessary else { return }
            connectionStore.markAuthorizationRequestCompleted()
            status = .connected
        } catch {
            // A status check should never block Stats. Leave the Connect card in place
            // so the player can explicitly retry Apple's authorization flow.
        }
    }

    func refresh() async {
        guard status == .connected else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let workouts = await soccerWorkoutsThisWeek()
        let calories = workouts.reduce(0.0) { $0 + energy(of: $1) }
        var meters = 0.0
        for workout in workouts {
            let workoutMeters = distance(of: workout)
            let intervalMeters: Double?
            if workoutMeters == nil || workoutMeters == 0 {
                intervalMeters = await distanceDuringWorkout(workout)
            } else {
                intervalMeters = nil
            }
            meters += HealthDistance.bestAvailableMeters(
                workoutMeters: workoutMeters,
                intervalMeters: intervalMeters
            )
        }
        let resting = await latestRestingHR()
        let steps = await stepsToday()

        summary = HealthSummary(
            soccerSessions: workouts.count,
            activeCalories: Int(calories.rounded()),
            distanceMiles: HealthDistance.miles(fromMeters: meters),
            restingHR: resting,
            stepsToday: steps
        )
        lastUpdated = Date()
    }

    // MARK: - Queries

    nonisolated private func soccerWorkoutsThisWeek() async -> [HKWorkout] {
        await withCheckedContinuation { continuation in
            let start = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            let datePredicate = HKQuery.predicateForSamples(withStart: start, end: Date())
            let soccerPredicate = HKQuery.predicateForWorkouts(with: .soccer)
            let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, soccerPredicate])
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
    }

    nonisolated private func latestRestingHR() async -> Double? {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(.restingHeartRate)
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
                let bpm = (samples?.first as? HKQuantitySample)?
                    .quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
                continuation.resume(returning: bpm)
            }
            store.execute(query)
        }
    }

    nonisolated private func stepsToday() async -> Int {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(.stepCount)
            let start = Calendar.current.startOfDay(for: Date())
            let predicate = HKQuery.predicateForSamples(withStart: start, end: Date())
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                let steps = stats?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                continuation.resume(returning: Int(steps))
            }
            store.execute(query)
        }
    }

    nonisolated private func energy(of workout: HKWorkout) -> Double {
        workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
    }

    nonisolated private func distance(of workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?.doubleValue(for: .meter())
    }

    /// Third-party and older workout writers do not always attach distance totals
    /// to the workout object. Query the walking/running samples recorded entirely
    /// inside the Soccer workout as the same fallback used by the post-game reader.
    nonisolated private func distanceDuringWorkout(_ workout: HKWorkout) async -> Double? {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(.distanceWalkingRunning)
            let predicate = HKQuery.predicateForSamples(
                withStart: workout.startDate,
                end: workout.endDate,
                options: [.strictStartDate, .strictEndDate]
            )
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                let meters = statistics?.sumQuantity()?.doubleValue(for: .meter())
                continuation.resume(returning: meters)
            }
            store.execute(query)
        }
    }
}
