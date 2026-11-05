//
//  DemoSeeder.swift
//  AdaptiveRIR
//
//  Debug-only demo data. Builds the Upper / Lower ×2 plan and replays every
//  session before a given week through the real engine, so Today, Plan,
//  History and Trends can be checked with months of training in them.
//
//  Launch with `-seedDemoWeek 15` on a fresh install. It never touches a
//  store that already has a plan, and seeded records are kept out of sync.
//

#if DEBUG
import Foundation
import SwiftData

enum DemoSeeder {

    static let launchKey = "seedDemoWeek"

    private static let coreMaxes: [CoreLift: Double] = [.squat: 140, .bench: 100, .deadlift: 180, .overheadPress: 60]

    /// True-strength gain per week, as a fraction of the starting 1RM.
    private static let weeklyGain: [CoreLift: Double] = [.squat: 0.0055, .bench: 0.0045, .deadlift: 0.005, .overheadPress: 0.004]

    /// Mon, Tue, Thu, Fri when the seeded weeks start on a Monday.
    private static let sessionDayOffsets = [0, 1, 3, 4]

    /// First working weight the lifter picks for each accessory (kg).
    private static let accessoryStartWeights: [String: Double] = [
        "seated-cable-row": 55, "chest-supported-row": 26, "dumbbell-row": 30, "machine-row": 60, "barbell-row": 70,
        "lat-pulldown": 60, "neutral-grip-pulldown": 60,
        "incline-dumbbell-press": 28, "cable-fly": 15, "dumbbell-bench-press": 32, "pec-deck": 50, "machine-chest-press": 70,
        "dumbbell-lateral-raise": 10, "cable-lateral-raise": 7.5, "machine-lateral-raise": 30,
        "face-pull": 25, "rear-delt-fly": 8, "reverse-pec-deck": 35,
        "ez-bar-curl": 30, "incline-dumbbell-curl": 12, "hammer-curl": 14, "cable-curl": 25, "preacher-curl": 25,
        "tricep-pushdown": 30, "overhead-cable-extension": 25, "skull-crusher": 30, "overhead-dumbbell-extension": 24,
        "leg-press": 180, "hack-squat": 100, "leg-extension": 55, "bulgarian-split-squat": 20,
        "lying-leg-curl": 40, "romanian-deadlift": 100, "seated-leg-curl": 45, "dumbbell-rdl": 30,
        "hip-thrust": 120, "cable-kickback": 15, "machine-hip-thrust": 100,
        "standing-calf-raise": 80, "seated-calf-raise": 50, "cable-crunch": 40,
        "barbell-shrug": 100, "dumbbell-shrug": 36, "wrist-curl": 30, "reverse-curl": 25,
    ]

    /// Seeds when launched with `-seedDemoWeek N` (N ≥ 2) and the store has no plan yet.
    @MainActor
    static func seedIfRequested(context: ModelContext) {
        let targetWeek = UserDefaults.standard.integer(forKey: launchKey)
        guard targetWeek >= 2, (try? context.fetchCount(FetchDescriptor<PlanRecord>())) == 0 else { return }
        do {
            try seed(currentWeek: targetWeek, context: context)
            UserDefaults.standard.set(true, forKey: "hasOnboarded")
        } catch {
            print("DemoSeeder failed: \(error)")
        }
    }

    // MARK: - Simulation

    /// Every session of weeks 1…currentWeek−1 is logged; the plan ends on day 1 of currentWeek.
    @MainActor
    private static func seed(currentWeek: Int, context: ModelContext) throws {
        guard var plan = makePlan() else { return }
        let completedWeeks = min(currentWeek, plan.totalWeeks + 1) - 1
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .day, value: -7 * completedWeeks, to: today) else { return }
        plan.createdAt = start

        var rng = SeededGenerator(state: 21)
        var logs: [WorkoutLog] = []   // newest first, like AppStore

        for week in 0..<completedWeeks {
            for offset in sessionDayOffsets {
                guard let day = plan.nextDay,
                      let date = calendar.date(byAdding: .day, value: week * 7 + offset, to: start),
                      let startedAt = calendar.date(byAdding: .minute, value: 17 * 60 + 30 + Int.random(in: 0..<90, using: &rng), to: date)
                else { continue }

                let rx = PlanEngine.prescription(for: day, plan: plan, logs: logs)
                let weeksTrained = Double(week) + Double(offset) / 7
                var log = WorkoutLog(
                    planID: rx.planID, planDayID: rx.planDayID, weekIndex: rx.weekIndex, isDeload: rx.isDeload, title: rx.title,
                    startedAt: startedAt, endedAt: startedAt.addingTimeInterval(Double(Int.random(in: 55...80, using: &rng)) * 60),
                    entries: rx.exercises.map { entryLog($0, plan: plan) }
                )
                for index in log.entries.indices {
                    if log.entries[index].role == .accessory {
                        performAccessory(&log.entries[index], rng: &rng)
                    } else {
                        let trueMax = trueMax(for: log.entries[index].exerciseID, weeksTrained: weeksTrained)
                        performPercentWork(&log.entries[index], trueMax: trueMax, rng: &rng)
                    }
                }
                plan = PlanEngine.applyCompletedWorkout(log, to: plan)
                logs.insert(log, at: 0)
            }
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601   // matches AppStore's decoder
        let planRecord = PlanRecord(id: plan.id, name: plan.name, styleRaw: "strength_rir", isActive: true, payload: try encoder.encode(plan), createdAt: start)
        planRecord.needsSync = false
        context.insert(planRecord)
        for log in logs {
            let record = WorkoutLogRecord(id: log.id, planID: log.planID, startedAt: log.startedAt, payload: try encoder.encode(log))
            record.needsSync = false
            context.insert(record)
        }
        try context.save()
    }

    /// Same inputs as the UI smoke test: all four lifts, Upper / Lower ×2, kg.
    private static func makePlan() -> TrainingPlan? {
        guard let split = SplitCatalog.all.first(where: { $0.id == "upper-lower-4" }) else { return nil }
        let increment = WeightUnit.kg.defaultIncrement
        var plan = TrainingPlan(
            name: "\(split.name) Block",
            splitName: split.name,
            days: SplitCatalog.planDays(split: split, coreLifts: CoreLift.allCases),
            coreLifts: CoreLift.allCases,
            referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: coreMaxes, increment: increment),
            roundingIncrement: increment
        )
        plan.state.trainingMaxes = plan.referenceMaxes
        return plan
    }

    /// Mirrors AppStore.startWorkout: sets start pre-filled with their targets.
    private static func entryLog(_ exercise: ExercisePrescription, plan: TrainingPlan) -> ExerciseEntryLog {
        ExerciseEntryLog(
            slotID: exercise.slotID, exerciseID: exercise.exerciseID, exerciseName: exercise.exerciseName,
            role: exercise.role, plannedSets: exercise.sets.count,
            trainingMax: exercise.role == .accessory ? nil : plan.trainingMax(for: exercise.exerciseID),
            sets: exercise.sets.map { set in
                SetLog(setNumber: set.setNumber, targetReps: set.targetReps, targetRIR: set.targetRIR,
                       targetWeight: set.targetWeight, reps: set.targetReps, weight: set.targetWeight, rir: set.targetRIR)
            }
        )
    }

    private static func trueMax(for exerciseID: String, weeksTrained: Double) -> Double {
        guard let parent = CoreLift.parent(of: exerciseID), let base = coreMaxes[parent] else { return 0 }
        return base * CoreLift.ratio(for: exerciseID) * (1 + (weeklyGain[parent] ?? 0) * weeksTrained)
    }

    /// Reps in the tank from inverse Epley, minus fatigue that builds set to set.
    /// Only the last set is rated, as in the workout screen; earlier sets keep the prefilled RIR.
    private static func performPercentWork(_ entry: inout ExerciseEntryLog, trueMax: Double, rng: inout SeededGenerator) {
        for index in entry.sets.indices where entry.sets[index].weight > 0 {
            let capacity = 30 * (trueMax / entry.sets[index].weight - 1) - Double(index) * 0.4 + Double.random(in: -0.75...0.75, using: &rng)
            let reps = min(entry.sets[index].targetReps, max(1, Int(capacity.rounded(.down))))
            entry.sets[index].reps = reps
            if index == entry.sets.count - 1 {
                entry.sets[index].rir = min(5, max(0, Int((capacity - Double(reps)).rounded())))
            }
            entry.sets[index].isCompleted = true
        }
    }

    /// Hits the target most sessions; the last set sometimes comes up a rep short.
    private static func performAccessory(_ entry: inout ExerciseEntryLog, rng: inout SeededGenerator) {
        let startWeight = accessoryStartWeights[entry.exerciseID] ?? 0
        for index in entry.sets.indices {
            let isLastSet = index == entry.sets.count - 1
            let shortfall = isLastSet && Double.random(in: 0..<1, using: &rng) < 0.3 ? 1 : 0
            if entry.sets[index].weight == 0 { entry.sets[index].weight = startWeight }
            entry.sets[index].reps = max(1, entry.sets[index].targetReps - shortfall)
            entry.sets[index].rir = max(0, entry.sets[index].targetRIR - shortfall)
            entry.sets[index].isCompleted = true
        }
    }
}

/// SplitMix64, so every seeded install gets the same history.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
#endif
