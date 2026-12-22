//
//  LoadRoundingTests.swift
//  AdaptiveRIRTests
//
//  Working weights round to the plate increment the way the sheet's MROUND
//  does: on exact decimal arithmetic, halves up.
//

import Foundation
import Testing
@testable import AdaptiveRIR

struct LoadRoundingTests {

    @Test func exactHalfwayLoadsRoundUp() {
        // 70 % of 87.5 kg is exactly 61.25 — halfway between the 60 and 62.5 kg
        // loads. 0.7 isn't exact in binary, so the product arrives as 61.2499…
        #expect(LoadRounding.round(87.5 * 0.7, increment: 2.5) == 62.5)
        #expect(LoadRounding.round(162.5 * 0.7, increment: 2.5) == 115)
        #expect(LoadRounding.round(175 * 0.7, increment: 5) == 125)
        #expect(LoadRounding.round(45 * 0.7, increment: 1) == 32)
    }

    @Test func ordinaryValuesAreUnchanged() {
        #expect(LoadRounding.round(105, increment: 2.5) == 105)
        #expect(LoadRounding.round(106.2, increment: 2.5) == 105)
        #expect(LoadRounding.round(106.3, increment: 2.5) == 107.5)
        #expect(LoadRounding.round(0, increment: 2.5) == 0)
        #expect(LoadRounding.round(101.3, increment: 0) == 101.3)   // no increment: leave it alone
    }

    /// Every working weight the program can ask for, rounded the way the sheet's
    /// MROUND does it: on exact decimal arithmetic, halves up.
    @Test func everyWeekOfBothTablesRoundsLikeExactDecimalMath() {
        var wrong: [String] = []
        for (name, table) in [("main", PlanEngine.mainIntensities), ("auxiliary", PlanEngine.auxiliaryIntensities)] {
            for increment in [1.25, 2.5, 5.0] {
                let step = Int((increment * 2000).rounded())                     // in 1/2000 kg
                for halfKilos in 40...1000 {                                      // maxes 20 … 500 kg
                    let trainingMax = Double(halfKilos) / 2
                    for (index, intensity) in table.enumerated() {
                        let product = halfKilos * Int((intensity * 1000).rounded())  // exact, in 1/2000 kg
                        let exact = Double(((2 * product + step) / (2 * step)) * step) / 2000
                        let actual = LoadRounding.round(trainingMax * intensity, increment: increment)
                        if abs(actual - exact) > 1e-9 {
                            wrong.append("\(name) week \(index + 1): \(trainingMax) kg × \(intensity) → \(actual), expected \(exact) (step \(increment))")
                        }
                    }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) loads off by a plate step, first: \(wrong.first ?? "")")
    }

    @Test func prescriptionRoundsAHalfwayLoadUp() {
        // Squat 87.5 kg in week 1 (70 %): 61.25 → 62.5, not 60.
        let p = edgePlan(maxes: [.squat: 87.5])
        let day = p.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let squat = PlanEngine.prescription(for: day, plan: p, logs: []).exercises.first { $0.exerciseID == "back-squat" }!
        #expect(squat.sets.allSatisfy { $0.targetWeight == 62.5 })
    }
}
