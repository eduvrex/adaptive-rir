//
//  BodyweightProgressionTests.swift
//  AdaptiveRIRTests
//
//  Double progression for bodyweight accessories (pull-ups, dips, push-ups).
//

import Foundation
import Testing
@testable import AdaptiveRIR

struct BodyweightProgressionTests {

    private let slot = ExerciseSlot(exerciseID: "pull-up", exerciseName: "Pull-Up", repLow: 6, repHigh: 12)

    private func pullUps(_ reps: [Int], weight: Double = 0, plan: UUID? = nil) -> WorkoutLog {
        WorkoutLog(planID: plan, title: "Pull", entries: [ExerciseEntryLog(
            slotID: slot.id, exerciseID: "pull-up", exerciseName: "Pull-Up",
            sets: reps.enumerated().map { SetLog(setNumber: $0.offset + 1, reps: $0.element, weight: weight, rir: 2, isCompleted: true) }
        )])
    }

    @Test func firstSessionStillStartsAtTheBottomOfTheRange() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [], increment: 2.5, isCompound: true)
        #expect(target.reps == 6)
    }

    @Test func repsClimbAtBodyweight() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [pullUps([8, 8, 8])], increment: 2.5, isCompound: true)
        #expect(target.weight == 0)
        #expect(target.reps == 9)
        #expect(!target.guidance.hasPrefix("First time"))
    }

    @Test func theWeakestSetSetsTheNextTarget() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [pullUps([12, 11, 9])], increment: 2.5, isCompound: true)
        #expect(target.weight == 0 && target.reps == 10)
    }

    @Test func toppingTheRangeAtBodyweightAddsALittleLoad() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [pullUps([12, 12, 12])], increment: 2.5, isCompound: true)
        #expect(target.weight == 2.5)
        #expect(target.reps == 6)
    }

    @Test func weightedPullUpsKeepTheNormalRule() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [pullUps([8, 8, 8], weight: 10)], increment: 2.5, isCompound: true)
        #expect(target.weight == 10 && target.reps == 9)
    }

    @Test func aMachineLoggedAtZeroStillAsksForAWeight() {
        let pulldown = ExerciseSlot(exerciseID: "lat-pulldown", exerciseName: "Lat Pulldown", repLow: 8, repHigh: 12)
        let log = WorkoutLog(title: "Pull", entries: [ExerciseEntryLog(
            exerciseID: "lat-pulldown", exerciseName: "Lat Pulldown",
            sets: [SetLog(setNumber: 1, reps: 10, weight: 0, rir: 2, isCompleted: true)])])
        let target = DoubleProgression.target(slot: pulldown, planID: nil, logs: [log], increment: 2.5, isCompound: false)
        #expect(target.weight == 0 && target.reps == 8)
        #expect(target.guidance.hasPrefix("First time"))
    }

    @Test func historyFromAnotherPlanIsIgnored() {
        let mine = UUID(), other = UUID()
        let logs = [pullUps([12, 12, 12], plan: other)]
        let target = DoubleProgression.target(slot: slot, planID: mine, logs: logs, increment: 2.5, isCompound: true)
        #expect(target.guidance.hasPrefix("First time"))
        // No plan filter: any history counts.
        #expect(DoubleProgression.target(slot: slot, planID: nil, logs: logs, increment: 2.5, isCompound: true).weight == 2.5)
    }
}
