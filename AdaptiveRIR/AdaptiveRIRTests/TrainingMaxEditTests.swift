//
//  TrainingMaxEditTests.swift
//  AdaptiveRIRTests
//
//  Editing a training max by hand (Plan tab) only accepts real weights.
//

import Foundation
import Testing
@testable import AdaptiveRIR

struct TrainingMaxEditTests {

    @Test func aRealWeightReplacesTheMaxAndRestartsTheCycleDelta() throws {
        var plan = edgePlan()
        plan.state.trainingMaxes["back-squat"] = 157.5      // auto-regulated up from 150
        let updated = try #require(PlanEngine.settingMax(160, for: "back-squat", in: plan))
        #expect(updated.state.trainingMaxes["back-squat"] == 160)
        #expect(updated.referenceMaxes["back-squat"] == 160)
        // Nothing else moves.
        #expect(updated.state.trainingMaxes["barbell-bench-press"] == plan.state.trainingMaxes["barbell-bench-press"])
        #expect(updated.state.weekIndex == plan.state.weekIndex)
    }

    @Test func valuesThatCannotBeAMaxAreRejected() {
        let plan = edgePlan()
        let rejected: [Double] = [0, -20, .infinity, -.infinity, .nan, 1e300, PlanEngine.maximumWeight + 1]
        for bad in rejected {
            #expect(PlanEngine.settingMax(bad, for: "back-squat", in: plan) == nil, "\(bad)")
        }
        // The text people can actually type: "inf" and "nan" are valid Doubles.
        #expect(Double("inf") == .infinity)
        #expect(Double("1e400") == .infinity)
        #expect(PlanEngine.settingMax(Double("inf") ?? 0, for: "back-squat", in: plan) == nil)
    }

    @Test func theUpperBoundMatchesTheNumberFields() {
        #expect(PlanEngine.settingMax(PlanEngine.maximumWeight, for: "back-squat", in: edgePlan()) != nil)
        #expect(NumberField.parse("999999") == PlanEngine.maximumWeight)
    }
}
