//
//  StoreEdgeCaseTests.swift
//  AdaptiveRIRTests
//
//  The store at its edges: partial sessions, light lifts, unit switches.
//

import Foundation
import SwiftData
import Testing
@testable import AdaptiveRIR

extension AppStoreTests {

    /// Bar weight the store will use: the Profile setting, else the unit's standard bar.
    private func expectedBar(_ store: AppStore) -> Double {
        let custom = UserDefaults.standard.double(forKey: "barWeight")
        return custom > 0 ? custom : store.displayUnit.defaultBar
    }

    @Test func aLightLiftIsNeverPrescribedBelowTheEmptyBar() throws {
        let store = try makeStore()
        // A beginner's 30 kg bench: the week-7 deload is 60 % = 18 kg, and the
        // variation seeds (92 % close grip → 27.5 kg at 50 %) are lighter still.
        var plan = makePlan()
        plan.referenceMaxes = PlanEngine.seedReferenceMaxes(coreMaxes: [.squat: 30, .bench: 30, .deadlift: 40, .overheadPress: 25], increment: 2.5)
        plan.state.trainingMaxes = plan.referenceMaxes
        plan.state.weekIndex = 7
        store.activatePlan(plan)

        let bar = expectedBar(store)
        for day in store.activePlan!.days {
            let rx = try #require(store.prescription(for: day))
            for exercise in rx.exercises where exercise.role != .accessory {
                for set in exercise.sets {
                    #expect(set.targetWeight >= bar, "\(exercise.exerciseName) prescribed \(set.targetWeight) with a \(bar) bar")
                }
            }
        }
    }

    @Test func switchingUnitsBackAndForthKeepsTheMaxesWithinTenGrams() throws {
        let store = try makeStore()
        var plan = makePlan()
        // Maxes the engine really produces: +0.5 %, +1.5 % and −2 % steps leave 2-decimal values.
        plan.state.trainingMaxes["back-squat"] = 150.75
        plan.state.trainingMaxes["barbell-bench-press"] = 101.5
        plan.state.trainingMaxes["front-squat"] = 127.5 * 0.98
        store.activatePlan(plan)
        let original = store.activePlan!.state.trainingMaxes

        for _ in 0..<5 {
            store.convertActivePlan(from: .kg, to: .lb)
            store.convertActivePlan(from: .lb, to: .kg)
        }
        let after = store.activePlan!.state.trainingMaxes
        for (id, value) in original {
            #expect(abs((after[id] ?? 0) - value) <= 0.01, "\(id): \(value) → \(after[id] ?? 0)")
        }
        #expect(store.activePlan!.roundingIncrement == 2.5)
    }

    @Test func aPartialSessionOnlyMovesTheLiftsItTrained() throws {
        let store = try makeStore()
        store.activatePlan(makePlan())
        let squatDay = store.activePlan!.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        store.startWorkout(from: try #require(store.prescription(for: squatDay)))

        // Three of the five squat sets, nothing else.
        var session = store.activeSession!
        let squat = session.log.entries.firstIndex { $0.exerciseID == "back-squat" }!
        for set in 0..<3 { session.log.entries[squat].sets[set].isCompleted = true }
        store.updateActiveSession(session)

        let before = store.activePlan!.state.trainingMaxes
        let summary = try #require(store.finishActiveSession())
        let after = store.activePlan!.state.trainingMaxes

        #expect(abs(after["back-squat"]! - before["back-squat"]! * 0.95) < 1e-9)       // 2 sets short → −5 %
        for (id, value) in before where id != "back-squat" { #expect(after[id] == value, "\(id)") }
        #expect(summary.maxChanges.map(\.id) == ["back-squat"])
        #expect(abs((summary.maxChanges.first?.percent ?? 0) + 5) < 1e-9)
        #expect(store.logs.first?.totalCompletedSets == 3)
        #expect(store.activePlan?.state.completedDayIDsThisWeek == [squatDay.id])
    }
}
