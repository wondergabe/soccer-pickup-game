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
    var distanceKm: Double
    var restingHR: Double?
    var stepsToday: Int
}

@MainActor
@Observable
final class HealthManager {

    enum Status {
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

    nonisolated private let store = HKHealthStore()
    private let connectedKey = "healthConnected"

    init() {
        if !HKHealthStore.isHealthDataAvailable() {
            status = .unavailable
        } else {
            status = UserDefaults.standard.bool(forKey: connectedKey) ? .connected : .notConnected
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
            try await store.requestAuthorization(toShare: [], read: readTypes)
            UserDefaults.standard.set(true, forKey: connectedKey)
            status = .connected
            Haptics.success()
            await refresh()
        } catch {
            // Authorization failed (e.g. missing entitlement); stay disconnected.
            status = .notConnected
        }
    }

    func refresh() async {
        guard status == .connected else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let workouts = await soccerWorkoutsThisWeek()
        let calories = workouts.reduce(0.0) { $0 + energy(of: $1) }
        let meters = workouts.reduce(0.0) { $0 + distance(of: $1) }
        let resting = await latestRestingHR()
        let steps = await stepsToday()

        summary = HealthSummary(
            soccerSessions: workouts.count,
            activeCalories: Int(calories.rounded()),
            distanceKm: meters / 1000,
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

    nonisolated private func distance(of workout: HKWorkout) -> Double {
        workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?.doubleValue(for: .meter()) ?? 0
    }
}
