//
//  EngineEdgeCaseTests.swift
//  AdaptiveRIRTests
//
//  The engine at its edges: plate rounding, week and deload boundaries,
//  extreme RIR values, partial sessions, plates, warm-ups and bodyweight
//  progression.
//

import Foundation
import Testing
@testable import AdaptiveRIR

/// A plan with whatever maxes the test needs, four days, kg plates.
func edgePlan(maxes: [CoreLift: Double] = [.squat: 150, .bench: 100, .deadlift: 180, .overheadPress: 60],
                  increment: Double = 2.5) -> TrainingPlan {
    let lifts = CoreLift.allCases.filter { maxes[$0] != nil }
    let split = SplitCatalog.all.first { $0.id == "upper-lower-4" }!
    var plan = TrainingPlan(
        name: "Edge", splitName: split.name,
        days: SplitCatalog.planDays(split: split, coreLifts: lifts), coreLifts: lifts,
        referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: maxes, increment: increment),
        roundingIncrement: increment
    )
    plan.state.trainingMaxes = plan.referenceMaxes
    return plan
}

func edgeEntry(_ id: String = "back-squat", role: SlotRole = .main, planned: Int? = 5, completed: [Int] = [1, 2, 3, 4, 5],
                   sets: Int = 5, lastRIR: Int = 3, targetRIR: Int = 3) -> ExerciseEntryLog {
    ExerciseEntryLog(
        exerciseID: id, exerciseName: id, role: role, plannedSets: planned,
        sets: (1...sets).map { number in
            SetLog(setNumber: number, targetReps: 5, targetRIR: targetRIR, targetWeight: 100, reps: 5, weight: 100,
                   rir: completed.last == number ? lastRIR : targetRIR, isCompleted: completed.contains(number))
        }
    )
}

// MARK: - Week and deload boundaries

struct WeekBoundaryTests {

    @Test func weekTableClampsOutsideTheCycle() {
        #expect(PlanEngine.weekRx(role: .main, week: 0).intensity == 0.70)
        #expect(PlanEngine.weekRx(role: .main, week: -5).intensity == 0.70)
        #expect(PlanEngine.weekRx(role: .main, week: 22).intensity == 0.60)
        #expect(PlanEngine.weekRx(role: .auxiliary, week: 500).intensity == 0.50)
    }

    @Test func repAndRIRTargetsAtTheEdgesOfEachBand() {
        let reps: [(Double, Int)] = [(0.50, 8), (0.575, 8), (0.60, 7), (0.625, 7), (0.65, 6), (0.675, 6), (0.70, 5), (0.725, 5),
                                     (0.75, 4), (0.775, 4), (0.80, 3), (0.825, 3), (0.85, 2), (0.875, 2), (0.90, 1), (1.0, 1)]
        for (intensity, expected) in reps { #expect(PlanEngine.repTarget(intensity: intensity) == expected, "reps at \(intensity)") }

        let rir: [(Double, Int)] = [(0.50, 3), (0.725, 3), (0.75, 2), (0.825, 2), (0.85, 1), (0.95, 1), (0.975, 0), (1.0, 0)]
        for (intensity, expected) in rir { #expect(PlanEngine.rirTarget(intensity: intensity) == expected, "RIR at \(intensity)") }
    }

    @Test func onlyTheLastWeekOfEachBlockIsADeload() {
        let p = edgePlan()
        for week in 1...21 { #expect(p.isDeload(week: week) == (week % 7 == 0), "week \(week)") }
        #expect(!p.isDeload(week: 22))
    }

    @Test func deloadWeeksUseTheDeloadIntensity() {
        for week in [7, 14, 21] {
            #expect(PlanEngine.weekRx(role: .main, week: week).intensity == 0.60)
            #expect(PlanEngine.weekRx(role: .auxiliary, week: week).intensity == 0.50)
        }
    }

    @Test func aDayCountsOnlyOncePerWeek() {
        var p = edgePlan()
        p = PlanEngine.markDayDone(p.days[0].id, in: p)
        p = PlanEngine.markDayDone(p.days[0].id, in: p)
        #expect(p.state.completedDayIDsThisWeek == [p.days[0].id])
        #expect(p.state.weekIndex == 1)
    }

    @Test func finishingWeek7LeavesTheDeloadBehind() {
        var p = edgePlan()
        p.state.weekIndex = 7
        for day in p.days { p = PlanEngine.markDayDone(day.id, in: p) }
        #expect(p.state.weekIndex == 8)
        #expect(!p.isDeloadWeek)
        #expect(!p.isCompleted)
    }

    @Test func finishingWeek21CompletesTheCycleOnWeek22() {
        var p = edgePlan()
        p.state.weekIndex = 21
        #expect(p.isDeloadWeek)
        for day in p.days { p = PlanEngine.markDayDone(day.id, in: p) }
        #expect(p.state.weekIndex == 22)
        #expect(p.isCompleted)
        #expect(!p.isDeloadWeek)
    }

    @Test func summaryAnnouncesTheDeloadAheadButNotAfterTheLastWeek() {
        func closingSummary(week: Int) -> SessionSummary {
            var before = edgePlan()
            before.state.weekIndex = week
            before.state.completedDayIDsThisWeek = before.days.dropLast().map(\.id)
            let last = before.days.last!
            let log = WorkoutLog(planID: before.id, planDayID: last.id, weekIndex: week, title: last.title, entries: [])
            let after = PlanEngine.applyCompletedWorkout(log, to: before)
            return SessionSummary.build(log: log, before: before, after: after, previousLogs: [])
        }
        let beforeDeload = closingSummary(week: 6)
        #expect(beforeDeload.weekCompleted == 6 && beforeDeload.nextWeekIsDeload)

        let deload = closingSummary(week: 7)
        #expect(deload.weekCompleted == 7 && !deload.nextWeekIsDeload)

        let lastWeek = closingSummary(week: 21)
        #expect(lastWeek.weekCompleted == 21 && !lastWeek.nextWeekIsDeload)

        // A session that doesn't close the week says nothing about weeks.
        let midWeek = edgePlan()
        let log = WorkoutLog(planID: midWeek.id, planDayID: midWeek.days[0].id, title: "A", entries: [])
        let after = PlanEngine.applyCompletedWorkout(log, to: midWeek)
        let summary = SessionSummary.build(log: log, before: midWeek, after: after, previousLogs: [])
        #expect(summary.weekCompleted == nil && !summary.nextWeekIsDeload)
    }
}

// MARK: - Auto-regulation at the edges

struct AutoRegulationEdgeTests {

    @Test func everyRIRGapMapsToTheSheetTable() {
        // Target 2, all 5 sets done: gap −4…+8.
        let expected: [Int: Double] = [-4: -0.02, -3: -0.02, -2: -0.02, -1: -0.02, 0: 0, 1: 0.005, 2: 0.01, 3: 0.015, 4: 0.02, 5: 0.03, 6: 0.03, 8: 0.03]
        for (gap, change) in expected {
            #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 2 + gap, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == change, "gap \(gap)")
        }
    }

    @Test func missingSetsOutweighEasyRIR() {
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 9, targetRIR: 2, setsCompleted: 4, setsPlanned: 5) == -0.02)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 9, targetRIR: 2, setsCompleted: 3, setsPlanned: 5) == -0.05)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 9, targetRIR: 2, setsCompleted: 1, setsPlanned: 5) == -0.05)
    }

    @Test func negativeRIRCountsAsBelowTarget() {
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: -1, targetRIR: 0, setsCompleted: 5, setsPlanned: 5) == -0.02)
    }

    @Test func targetZeroWeekIsOnTargetAtZero() {
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 0, targetRIR: 0, setsCompleted: 1, setsPlanned: 1) == 0)
    }

    @Test func partialSessionsAreReadFromTheCompletedSets() {
        // 3 of 5 done → −5 %; 4 of 5 → −2 %; 4 done with a gap in the middle is still 4.
        #expect(PlanEngine.adjustment(for: edgeEntry(completed: [1, 2, 3])) == -0.05)
        #expect(PlanEngine.adjustment(for: edgeEntry(completed: [1, 2, 3, 4])) == -0.02)
        #expect(PlanEngine.adjustment(for: edgeEntry(completed: [1, 2, 3, 5], lastRIR: 3)) == -0.02)
    }

    @Test func nothingCompletedMeansNoAdjustment() {
        #expect(PlanEngine.adjustment(for: edgeEntry(completed: [])) == nil)
        #expect(PlanEngine.adjustment(for: edgeEntry(role: .accessory)) == nil)
        #expect(PlanEngine.adjustment(for: edgeEntry(role: .auxiliary, lastRIR: 6)) == 0.015)
    }

    @Test func entriesWithoutAPlannedCountFallBackToTheirSetCount() {
        // Old or freestyle logs have no plannedSets: 5 sets listed, 5 done → no penalty.
        #expect(PlanEngine.adjustment(for: edgeEntry(planned: nil)) == 0)
        #expect(PlanEngine.adjustment(for: edgeEntry(planned: nil, completed: [1, 2, 3, 4])) == -0.02)
    }

    @Test func aWorkoutWithNothingCompletedMovesTheDayButNoMax() {
        let p = edgePlan()
        let log = WorkoutLog(planID: p.id, planDayID: p.days[0].id, title: p.days[0].title, entries: [edgeEntry(completed: [])])
        let after = PlanEngine.applyCompletedWorkout(log, to: p)
        #expect(after.state.trainingMaxes == p.state.trainingMaxes)
        #expect(after.state.completedDayIDsThisWeek == [p.days[0].id])
    }

    @Test func aLogWithoutADayLeavesTheWeekAlone() {
        let p = edgePlan()
        let log = WorkoutLog(planID: p.id, title: "Freestyle", entries: [edgeEntry(lastRIR: 6)])
        let after = PlanEngine.applyCompletedWorkout(log, to: p)
        #expect(after.state.completedDayIDsThisWeek.isEmpty)
        #expect(after.trainingMax(for: "back-squat") > p.trainingMax(for: "back-squat"))
    }

    @Test func onlyTheLoggedLiftMoves() {
        let p = edgePlan()
        let log = WorkoutLog(planID: p.id, planDayID: p.days[0].id, title: "A", entries: [edgeEntry("back-squat", lastRIR: 6)])
        let after = PlanEngine.applyCompletedWorkout(log, to: p)
        for (id, value) in p.state.trainingMaxes where id != "back-squat" { #expect(after.trainingMax(for: id) == value, "\(id)") }
        #expect(abs(after.trainingMax(for: "back-squat") - 150 * 1.015) < 1e-9)
    }

    @Test func aLiftWithoutAMaxIsSkippedNotInvented() {
        let p = edgePlan(maxes: [.bench: 100])
        let log = WorkoutLog(planID: p.id, planDayID: p.days[0].id, title: "A", entries: [edgeEntry("back-squat", lastRIR: 6)])
        #expect(PlanEngine.applyCompletedWorkout(log, to: p).state.trainingMaxes["back-squat"] == nil)
    }

    @Test func aLongRunOfBadSessionsNeverReachesZero() {
        var p = edgePlan()
        let day = p.days[0]
        for _ in 0..<300 {
            let log = WorkoutLog(planID: p.id, planDayID: day.id, title: "A", entries: [edgeEntry(completed: [1, 2])])
            p = PlanEngine.applyCompletedWorkout(log, to: p)
        }
        let squat = p.trainingMax(for: "back-squat")
        #expect(squat > 0 && squat.isFinite)
    }

    @Test func e1RMIgnoresNegativeRIRAndTinySets() {
        #expect(E1RM.estimate(weight: 100, reps: 5, rir: -3) == E1RM.estimate(weight: 100, reps: 5, rir: 0))
        #expect(E1RM.estimate(weight: 100, reps: 0, rir: 0) == nil)
        #expect(E1RM.estimate(weight: -5, reps: 5, rir: 0) == nil)
        #expect(E1RM.estimate(weight: 100, reps: 12, rir: 0) != nil)
        #expect(E1RM.estimate(weight: 100, reps: 12, rir: 1) == nil)
    }
}

// MARK: - Plates and warm-ups

struct PlateAndWarmUpEdgeTests {

    @Test func everyLoadInTheGridCanBeBuiltFromTheStandardPlates() {
        let kg = Plates.available(for: .kg)
        for step in 0...120 {
            let total = 20 + Double(step) * 2.5                      // 20 … 320 kg in 2.5 kg jumps
            let sides = Plates.perSide(total: total, bar: 20, plates: kg)
            #expect(sides != nil, "\(total) kg")
            if let sides { #expect(abs(20 + 2 * sides.reduce(0, +) - total) < 1e-9, "\(total) kg") }
        }
        let lb = Plates.available(for: .lb)
        for step in 0...120 {
            let total = 45 + Double(step) * 5                        // 45 … 645 lb in 5 lb jumps
            let sides = Plates.perSide(total: total, bar: 45, plates: lb)
            #expect(sides != nil, "\(total) lb")
            if let sides { #expect(abs(45 + 2 * sides.reduce(0, +) - total) < 1e-9, "\(total) lb") }
        }
    }

    @Test func platesAreLoadedHeaviestFirst() {
        let sides = Plates.perSide(total: 187.5, bar: 20, plates: Plates.available(for: .kg))!
        #expect(sides == sides.sorted(by: >))
    }

    @Test func tinyFloatingNoiseDoesNotBreakALoad() {
        #expect(Plates.perSide(total: 100.0000001, bar: 20, plates: Plates.available(for: .kg)) == [20, 20])
        #expect(Plates.perSide(total: 99.9999999, bar: 20, plates: Plates.available(for: .kg)) == [20, 20])
    }

    @Test func impossibleLoadsReturnNil() {
        #expect(Plates.perSide(total: 19.9, bar: 20, plates: Plates.available(for: .kg)) == nil)    // lighter than the bar
        #expect(Plates.perSide(total: 100, bar: 0, plates: Plates.available(for: .kg)) == nil)     // no bar
        #expect(Plates.perSide(total: 101.3, bar: 20, plates: Plates.available(for: .kg)) == nil)  // between plates
        #expect(Plates.perSide(total: 21, bar: 20, plates: Plates.available(for: .lb)) == nil)
    }

    @Test func warmUpRampsAreAscendingLoadableAndBelowTheWorkingWeight() {
        for step in 1...120 {
            let working = 20 + Double(step) * 2.5
            let ramp = WarmUp.steps(workingWeight: working, bar: 20, increment: 2.5)
            #expect(ramp.first?.weight == 20, "\(working)")
            #expect(ramp.map(\.weight) == ramp.map(\.weight).sorted() && Set(ramp.map(\.weight)).count == ramp.count, "\(working)")
            #expect(ramp.allSatisfy { $0.weight < working }, "\(working)")
            #expect(ramp.allSatisfy { $0.weight.truncatingRemainder(dividingBy: 2.5) == 0 }, "\(working)")
            #expect(ramp.map(\.reps) == ramp.map(\.reps).sorted(by: >) && ramp.allSatisfy { [8, 5, 3, 1].contains($0.reps) }, "\(working)")
        }
    }

    @Test func warmUpsNeedARealBarAndAHeavierWorkingWeight() {
        #expect(WarmUp.steps(workingWeight: 100, bar: 0, increment: 2.5).isEmpty)
        #expect(WarmUp.steps(workingWeight: 15, bar: 20, increment: 2.5).isEmpty)
        #expect(WarmUp.steps(workingWeight: 20, bar: 20, increment: 2.5).isEmpty)
        #expect(WarmUp.steps(workingWeight: 22.5, bar: 20, increment: 2.5).map(\.weight) == [20])
    }

    @Test func poundWarmUpsStayOnFivePoundJumps() {
        let ramp = WarmUp.steps(workingWeight: 220, bar: 45, increment: 5)
        #expect(ramp.map(\.weight) == [45, 110, 155, 185])
    }
}

// MARK: - Unit conversion

struct UnitConversionEdgeTests {

    @Test func kilosAndPoundsRoundTripExactly() {
        for kg in stride(from: 0.0, through: 500, by: 0.25) {
            let back = UnitConversion.convert(UnitConversion.convert(kg, from: .kg, to: .lb), from: .lb, to: .kg)
            #expect(abs(back - kg) < 1e-9, "\(kg)")
        }
        #expect(UnitConversion.convert(0, from: .kg, to: .lb) == 0)
        #expect(abs(UnitConversion.convert(45, from: .lb, to: .kg) - 20.411) < 0.001)
    }

    @Test func convertedMaxesSurviveARoundTripWithinTenGrams() {
        for hundredths in stride(from: 2_000, through: 30_000, by: 5) {       // 20.00 … 300.00 kg
            let kg = Double(hundredths) / 100
            let lb = UnitConversion.convertMax(kg, from: .kg, to: .lb)
            let back = UnitConversion.convertMax(lb, from: .lb, to: .kg)
            #expect(abs(back - kg) <= 0.01, "\(kg) kg → \(lb) lb → \(back) kg")
        }
        #expect(UnitConversion.convertMax(100, from: .kg, to: .kg) == 100)
    }

    @Test func convertingALogForDisplayNeverMovesAWeightByMoreThanAQuarterUnit() {
        for kg in stride(from: 20.0, through: 300, by: 2.5) {
            let log = WorkoutLog(title: "A", entries: [ExerciseEntryLog(
                exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, trainingMax: kg,
                sets: [SetLog(setNumber: 1, targetWeight: kg, reps: 5, weight: kg, rir: 3, isCompleted: true)])], unit: "kg")
            let lb = log.converted(to: .lb).entries[0].sets[0].weight
            #expect(abs(lb - UnitConversion.convert(kg, from: .kg, to: .lb)) <= 0.25 + 1e-9, "\(kg) kg")
        }
    }
}
