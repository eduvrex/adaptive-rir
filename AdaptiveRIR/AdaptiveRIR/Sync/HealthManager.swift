//
//  HealthManager.swift
//  AdaptiveRIR
//
//  Apple Health: saves each session as a strength-training workout and,
//  while the session runs, reads live heart rate from whatever HealthKit
//  source is streaming it (AirPods Pro 3 or an Apple Watch). Everything is
//  behind the "Save to Apple Health" switch in Profile.
//

import Combine
import Foundation
import HealthKit

@MainActor
final class HealthManager: NSObject, ObservableObject {

    @Published var currentHeartRate: Double?
    @Published var averageHeartRate: Double?
    @Published var maxHeartRate: Double?
    @Published var isSessionRunning = false
    @Published var lastError: String?

    private let store = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var sessionStart: Date?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var isAuthorized: Bool {
        isAvailable && store.authorizationStatus(for: .workoutType()) == .sharingAuthorized
    }

    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    // MARK: - Authorization

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        let share: Set<HKSampleType> = [.workoutType()]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), .workoutType()]
        do {
            try await store.requestAuthorization(toShare: share, read: read)
        } catch {
            lastError = error.localizedDescription
        }
        return isAuthorized
    }

    // MARK: - Live session

    /// Start an iPhone workout session so heart-rate sources stream into it.
    func startSession() {
        guard isAuthorized, session == nil else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let start = Date()
        sessionStart = start
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
            builder.delegate = self
            self.session = session
            self.builder = builder
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { _, _ in }
            isSessionRunning = true
        } catch {
            // No live session on this device: the workout is still saved at the end.
            lastError = error.localizedDescription
            session = nil
            builder = nil
        }
    }

    /// End the session. `save` writes the workout (with any heart rate
    /// collected); `false` discards it. Falls back to a plain workout save
    /// when no live session could be started.
    func endSession(save: Bool, title: String, startedAt: Date) {
        defer {
            session = nil
            builder = nil
            sessionStart = nil
            isSessionRunning = false
            currentHeartRate = nil
        }
        if let session, let builder {
            session.end()
            guard save else { builder.discardWorkout(); return }
            let end = Date()
            builder.endCollection(withEnd: end) { _, _ in
                builder.finishWorkout { _, _ in }
            }
        } else if save, isAuthorized {
            saveWorkout(start: startedAt, end: Date())
        }
    }

    /// Plain save without live data (older devices, or when the session failed).
    private func saveWorkout(start: Date, end: Date) {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        builder.beginCollection(withStart: start) { _, _ in
            builder.endCollection(withEnd: end) { _, _ in
                builder.finishWorkout { _, _ in }
            }
        }
    }

    func resetReadings() {
        currentHeartRate = nil
        averageHeartRate = nil
        maxHeartRate = nil
    }
}

extension HealthManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartRate), let statistics = workoutBuilder.statistics(for: heartRate) else { return }
        let current = statistics.mostRecentQuantity()?.doubleValue(for: Self.bpm)
        let average = statistics.averageQuantity()?.doubleValue(for: Self.bpm)
        let maximum = statistics.maximumQuantity()?.doubleValue(for: Self.bpm)
        Task { @MainActor in
            self.currentHeartRate = current
            self.averageHeartRate = average
            self.maxHeartRate = maximum
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
