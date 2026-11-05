//
//  AppStoreTests.swift
//  AdaptiveRIRTests
//
//  The store against an in-memory SwiftData container: the full
//  activate → log → delete → undo → backup → import loop.
//

import Foundation
import SwiftData
import Testing
@testable import AdaptiveRIR

@MainActor
struct AppStoreTests {

    /// A ModelContext doesn't keep its container alive, so hold every
    /// container for the run; otherwise the first fetch traps.
    private static var containers: [ModelContainer] = []

    private func makeStore() throws -> AppStore {
        let schema = Schema([PlanRecord.self, WorkoutLogRecord.self, CustomExerciseRecord.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        Self.containers.append(container)
        return AppStore(context: container.mainContext)
    }

    private func makePlan() -> TrainingPlan {
        let split = SplitCatalog.all.first { $0.id == "upper-lower-4" }!
        var plan = TrainingPlan(
            name: "Store Test", splitName: split.name,
            days: SplitCatalog.planDays(split: split, coreLifts: CoreLift.allCases), coreLifts: CoreLift.allCases,
            referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: [.squat: 150, .bench: 100, .deadlift: 180, .overheadPress: 60], increment: 2.5),
            roundingIncrement: 2.5
        )
        plan.state.trainingMaxes = plan.referenceMaxes
        return plan
    }

    @Test func fullLoop() throws {
        let store = try makeStore()
        store.activatePlan(makePlan())
        #expect(store.activePlan != nil)
        #expect(store.archivedPlans.isEmpty)

        // Start, complete every set, finish.
        let day = store.activePlan!.nextDay!
        let rx = store.prescription(for: day)!
        store.startWorkout(from: rx)
        var session = store.activeSession!
        for e in session.log.entries.indices {
            for s in session.log.entries[e].sets.indices {
                session.log.entries[e].sets[s].isCompleted = true
                if session.log.entries[e].role == .accessory { session.log.entries[e].sets[s].weight = 40 }
            }
        }
        store.updateActiveSession(session)
        let summary = store.finishActiveSession()
        #expect(summary != nil)
        #expect(store.activeSession == nil)
        #expect(store.logs.count == 1)
        #expect(store.logs.first?.unit == store.displayUnit.rawValue)
        #expect(store.activePlan?.state.completedDayIDsThisWeek == [day.id])

        // Delete and undo.
        let log = store.logs[0]
        store.deleteLog(log)
        #expect(store.logs.isEmpty)
        store.restoreLog(log)
        #expect(store.logs.map(\.id) == [log.id])

        // Archive, reactivate.
        let plan = store.activePlan!
        store.deactivateActivePlan()
        #expect(store.activePlan == nil)
        #expect(store.archivedPlans.map(\.id) == [plan.id])
        store.reactivatePlan(plan)
        #expect(store.activePlan?.id == plan.id)
        #expect(store.archivedPlans.isEmpty)

        // Backup round-trips into a fresh store.
        let url = try #require(store.exportBackupURL())
        let fresh = try makeStore()
        let added = try #require(fresh.importBackup(from: url))
        #expect(added.plans == 1 && added.logs == 1)
        #expect(fresh.activePlan?.id == plan.id)
        #expect(fresh.logs.map(\.id) == [log.id])
        // Importing twice adds nothing.
        #expect(fresh.importBackup(from: url)?.logs == 0)
    }

    @Test func replacingAPlanArchivesTheOldOne() throws {
        let store = try makeStore()
        let first = makePlan()
        store.activatePlan(first)
        var second = makePlan()
        second.name = "Second"
        store.activatePlan(second)
        #expect(store.activePlan?.name == "Second")
        #expect(store.archivedPlans.map(\.id) == [first.id])
    }
}

struct ResilienceTests {

    @Test func numberParsingIsBounded() {
        #expect(NumberField.parse("72,5") == 72.5)
        #expect(NumberField.parse(" 100 ") == 100)
        #expect(NumberField.parse("1e400") == 0)
        #expect(NumberField.parse("-20") == 0)
        #expect(NumberField.parse("abc") == 0)
        #expect(NumberField.parse("999999") == 99_999)
    }

    @Test func zeroBlockSizeNeverDivides() {
        var plan = TrainingPlan(name: "Odd", days: [])
        plan.blockSize = 0
        plan.totalWeeks = 0
        #expect(!plan.isDeloadWeek)
        #expect(!plan.isDeload(week: 7))
        #expect(plan.daysRemainingThisWeek == 0)
    }

    @Test func logConversionScalesEveryWeight() {
        let log = WorkoutLog(title: "Lower A", entries: [ExerciseEntryLog(
            exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, trainingMax: 100,
            sets: [SetLog(setNumber: 1, targetWeight: 70, reps: 5, weight: 70, rir: 3, isCompleted: true)]
        )], unit: "kg")
        let lb = log.converted(to: .lb)
        #expect(lb.unit == "lb")
        #expect(abs((lb.entries[0].sets[0].weight) - 154.5) < 0.001)       // 154.32 → nearest 0.5
        #expect(abs((lb.entries[0].trainingMax ?? 0) - 220.5) < 0.001)
        // Unknown unit: left alone.
        let untagged = WorkoutLog(title: "Old", entries: [])
        #expect(untagged.converted(to: .lb).unit == nil)
    }
}
