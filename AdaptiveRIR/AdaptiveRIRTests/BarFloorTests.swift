//
//  BarFloorTests.swift
//  AdaptiveRIRTests
//
//  A percent-based barbell lift is never prescribed lighter than the empty
//  bar: a light training max, a deload or a low-percent variation can
//  otherwise ask for a load nobody can build.
//

import Foundation
import Testing
@testable import AdaptiveRIR

struct BarFloorTests {

    private func benchDay(_ plan: TrainingPlan) -> PlanDay {
        plan.days.first { $0.slots.contains { $0.exerciseID == "barbell-bench-press" } }!
    }

    @Test func aLightDeloadStaysAtTheBar() {
        var plan = edgePlan(maxes: [.bench: 30])
        plan.state.weekIndex = 7                                   // 60 % of 30 = 18 → 17.5
        let bench = PlanEngine.prescription(for: benchDay(plan), plan: plan, logs: [], bar: 20)
            .exercises.first { $0.exerciseID == "barbell-bench-press" }!
        #expect(bench.sets.allSatisfy { $0.targetWeight == 20 })
        #expect(bench.guidance.contains("empty bar"))
    }

    @Test func variationsFloorToo() {
        var plan = edgePlan(maxes: [.bench: 30])
        plan.state.weekIndex = 7                                   // close grip 27.5 × 50 % = 13.75
        let rx = PlanEngine.prescription(for: benchDay(plan), plan: plan, logs: [], bar: 20)
        for exercise in rx.exercises where exercise.role != .accessory {
            #expect(exercise.sets.allSatisfy { $0.targetWeight >= 20 }, "\(exercise.exerciseName)")
        }
    }

    @Test func loadsAboveTheBarAreUntouched() {
        let plan = edgePlan()
        let day = plan.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let withBar = PlanEngine.prescription(for: day, plan: plan, logs: [], bar: 20)
        let withoutBar = PlanEngine.prescription(for: day, plan: plan, logs: [])
        func weights(_ rx: WorkoutPrescription) -> [[Double]] { rx.exercises.map { $0.sets.map(\.targetWeight) } }
        #expect(weights(withBar) == weights(withoutBar))
        #expect(withBar.exercises.first { $0.exerciseID == "back-squat" }?.guidance.contains("empty bar") == false)
    }

    @Test func aCustomLighterBarSetsTheFloor() {
        var plan = edgePlan(maxes: [.bench: 30])
        plan.state.weekIndex = 7
        let bench = PlanEngine.prescription(for: benchDay(plan), plan: plan, logs: [], bar: 15)
            .exercises.first { $0.exerciseID == "barbell-bench-press" }!
        #expect(bench.sets.allSatisfy { $0.targetWeight == 17.5 })   // already above a 15 kg bar
    }

    @Test func noMaxStillMeansPickAWeight() {
        var plan = edgePlan(maxes: [.bench: 100])
        plan.state.trainingMaxes["barbell-bench-press"] = nil
        plan.referenceMaxes["barbell-bench-press"] = nil
        let bench = PlanEngine.prescription(for: benchDay(plan), plan: plan, logs: [], bar: 20)
            .exercises.first { $0.exerciseID == "barbell-bench-press" }!
        #expect(bench.sets.allSatisfy { $0.targetWeight == 0 })
    }

    @Test func accessoriesAreNotFloored() {
        let plan = edgePlan()
        let day = plan.days.first { $0.slots.contains { $0.role == .accessory } }!
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: [], bar: 20)
        // No history: the accessory asks the lifter to pick a weight.
        #expect(rx.exercises.filter { $0.role == .accessory }.allSatisfy { $0.sets.allSatisfy { $0.targetWeight == 0 } })
    }
}
