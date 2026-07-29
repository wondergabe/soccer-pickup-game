//
//  HealthSessionService.swift
//  Game Finded
//
//  Reads per-game Soccer workout metrics from Apple Health. It is read-only and
//  returns optional values because wearable sources do not all publish every type.
//

import Foundation
import HealthKit

@MainActor
final class HealthSessionService: HealthSessionServicing {
    private let store: HKHealthStore
    private let connectionStore: HealthConnectionStoring
    private let authorizationService: HealthAuthorizationServicing

    init(
        connectionStore: HealthConnectionStoring = UserDefaultsHealthConnectionStore(),
        authorizationService: HealthAuthorizationServicing? = nil
    ) {
        let healthStore = HKHealthStore()
        store = healthStore
        self.connectionStore = connectionStore
        self.authorizationService = authorizationService
            ?? HealthAuthorizationService(store: healthStore)
    }

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var authorizationRequested: Bool {
        connectionStore.hasCompletedAuthorizationRequest
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.stepCount)
        ]
    }

    func restoreAuthorizationState() async {
        guard isAvailable, !authorizationRequested else { return }
        guard let requestStatus = try? await authorizationService.requestStatusForAuthorization(
            readTypes: readTypes
        ), requestStatus == .unnecessary else { return }
        connectionStore.markAuthorizationRequestCompleted()
    }

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await authorizationService.requestAuthorization(readTypes: readTypes)
        connectionStore.markAuthorizationRequestCompleted()
    }

    func soccerWorkouts(from start: Date, to end: Date) async throws -> [HealthWorkoutCandidate] {
        let datePredicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let soccerPredicate = HKQuery.predicateForWorkouts(with: .soccer)
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [datePredicate, soccerPredicate])

        let workouts: [HKWorkout] = try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
                }
            }
            store.execute(query)
        }

        return workouts.map {
            HealthWorkoutCandidate(
                id: $0.uuid,
                startDate: $0.startDate,
                endDate: $0.endDate,
                sourceName: $0.sourceRevision.source.name
            )
        }
    }

    func metrics(for candidate: HealthWorkoutCandidate) async throws -> HealthSessionMetrics {
        let workout = try await workout(id: candidate.id)
        let interval = DateInterval(start: workout.startDate, end: workout.endDate)

        let workoutSteps = sum(workout, type: HKQuantityType(.stepCount), unit: .count())
        let workoutDistance = sum(workout, type: HKQuantityType(.distanceWalkingRunning), unit: .meter())
        let workoutEnergy = sum(workout, type: HKQuantityType(.activeEnergyBurned), unit: .kilocalorie())
        let workoutHeartRate = workout.statistics(for: HKQuantityType(.heartRate))
        let bpm = HKUnit.count().unitDivided(by: .minute())

        var steps = workoutSteps
        if steps == nil {
            steps = await cumulativeSum(type: HKQuantityType(.stepCount), unit: .count(), interval: interval)
        }
        var distance = workoutDistance
        if distance == nil {
            distance = await cumulativeSum(
                type: HKQuantityType(.distanceWalkingRunning),
                unit: .meter(),
                interval: interval
            )
        }
        var energy = workoutEnergy
        if energy == nil {
            energy = await cumulativeSum(
                type: HKQuantityType(.activeEnergyBurned),
                unit: .kilocalorie(),
                interval: interval
            )
        }

        var averageHeartRate = workoutHeartRate?.averageQuantity()?.doubleValue(for: bpm)
        var maximumHeartRate = workoutHeartRate?.maximumQuantity()?.doubleValue(for: bpm)
        if averageHeartRate == nil || maximumHeartRate == nil {
            let fallback = await heartRateStatistics(interval: interval)
            averageHeartRate = averageHeartRate ?? fallback.average
            maximumHeartRate = maximumHeartRate ?? fallback.maximum
        }

        return HealthSessionMetrics(
            workoutID: workout.uuid,
            sourceName: workout.sourceRevision.source.name,
            startDate: workout.startDate,
            endDate: workout.endDate,
            duration: workout.duration,
            steps: steps.map { Int($0.rounded()) },
            distanceMeters: distance,
            activeCalories: energy,
            averageHeartRate: averageHeartRate,
            maximumHeartRate: maximumHeartRate
        )
    }

    // MARK: - HealthKit queries

    private func workout(id: UUID) async throws -> HKWorkout {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: .workoutType(),
                predicate: HKQuery.predicateForObject(with: id),
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let workout = samples?.first as? HKWorkout {
                    continuation.resume(returning: workout)
                } else {
                    continuation.resume(throwing: HealthSessionError.workoutUnavailable)
                }
            }
            store.execute(query)
        }
    }

    private func sum(_ workout: HKWorkout, type: HKQuantityType, unit: HKUnit) -> Double? {
        workout.statistics(for: type)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func cumulativeSum(
        type: HKQuantityType,
        unit: HKUnit,
        interval: DateInterval
    ) async -> Double? {
        await withCheckedContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start,
                end: interval.end,
                options: [.strictStartDate, .strictEndDate]
            )
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                continuation.resume(returning: statistics?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private func heartRateStatistics(interval: DateInterval) async -> (average: Double?, maximum: Double?) {
        await withCheckedContinuation { continuation in
            let type = HKQuantityType(.heartRate)
            let bpm = HKUnit.count().unitDivided(by: .minute())
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start,
                end: interval.end,
                options: [.strictStartDate, .strictEndDate]
            )
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: [.discreteAverage, .discreteMax]
            ) { _, statistics, _ in
                continuation.resume(returning: (
                    statistics?.averageQuantity()?.doubleValue(for: bpm),
                    statistics?.maximumQuantity()?.doubleValue(for: bpm)
                ))
            }
            store.execute(query)
        }
    }
}

private enum HealthSessionError: Error {
    case workoutUnavailable
}
