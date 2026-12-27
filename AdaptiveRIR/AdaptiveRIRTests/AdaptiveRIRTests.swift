//
//  AdaptiveRIRTests.swift
//  AdaptiveRIRTests
//
//  Engine behaviour: auto-regulation table, prescriptions, max seeding,
//  plan-day generation, week rollover, double progression.
//

import Foundation
import Testing
@testable import AdaptiveRIR

private func makePlan(lifts: [CoreLift] = CoreLift.allCases, splitID: String = "upper-lower-4") -> TrainingPlan {
    let split = SplitCatalog.all.first { $0.id == splitID }!
    let maxes: [CoreLift: Double] = [.squat: 150, .bench: 100, .deadlift: 180, .overheadPress: 60]
        .filter { lifts.contains($0.key) }
    var plan = TrainingPlan(
        name: "Test Block",
        splitName: split.name,
        days: SplitCatalog.planDays(split: split, coreLifts: lifts),
        coreLifts: lifts,
        referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: maxes, increment: 2.5),
        roundingIncrement: 2.5
    )
    plan.state.trainingMaxes = plan.referenceMaxes
    return plan
}

struct AutoRegulationTests {

    @Test func adjustmentTableMatchesSBS() {
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 2, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == 0)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 3, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == 0.005)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 4, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == 0.01)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 7, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == 0.03)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 1, targetRIR: 2, setsCompleted: 5, setsPlanned: 5) == -0.02)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 2, targetRIR: 2, setsCompleted: 4, setsPlanned: 5) == -0.02)
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 2, targetRIR: 2, setsCompleted: 3, setsPlanned: 5) == -0.05)
        // An extra set is never a penalty.
        #expect(PlanEngine.trainingMaxAdjustment(lastSetRIR: 2, targetRIR: 2, setsCompleted: 6, setsPlanned: 5) == 0)
    }
}

struct SeedingTests {

    @Test func variationsSeedFromParentRatio() {
        let maxes = PlanEngine.seedReferenceMaxes(coreMaxes: [.squat: 150, .bench: 100], increment: 2.5)
        #expect(maxes["back-squat"] == 150)
        #expect(maxes["front-squat"] == 127.5)          // 0.85
        #expect(maxes["paused-squat"] == 137.5)         // 0.92 → 138, rounded to 2.5
        #expect(maxes["close-grip-bench-press"] == 92.5)  // 0.92
        #expect(maxes["incline-barbell-press"] == 85)   // 0.85
        #expect(maxes["conventional-deadlift"] == nil)  // not chosen
    }

    @Test func parentLookup() {
        #expect(CoreLift.parent(of: "sumo-deadlift") == .deadlift)
        #expect(CoreLift.parent(of: "push-press") == .overheadPress)
        #expect(CoreLift.parent(of: "lat-pulldown") == nil)
    }
}

struct LayoutTests {

    @Test func everyChosenLiftIsMainExactlyOnce() {
        for split in SplitCatalog.all {
            for lifts in [[CoreLift.squat], [.squat, .bench], [.squat, .bench, .deadlift], CoreLift.allCases] {
                let days = SplitCatalog.planDays(split: split, coreLifts: lifts)
                let mains = days.flatMap(\.slots).filter { $0.role == .main }.map(\.exerciseID).sorted()
                #expect(mains == lifts.map(\.exerciseID).sorted(), "\(split.id) \(lifts)")
                #expect(days.count == split.daysPerWeek)
                #expect(days.allSatisfy { (4...6).contains($0.slots.count) }, "\(split.id) sizes \(days.map { $0.slots.count })")
            }
        }
    }

    @Test func upperLowerPutsSquatAndDeadliftOnDifferentLowerDays() {
        let plan = makePlan()
        let lowerDays = plan.days.filter { $0.title.hasPrefix("Lower") }
        #expect(lowerDays.count == 2)
        let mains = lowerDays.map { day in day.slots.filter { $0.role == .main }.map(\.exerciseID) }
        #expect(mains.contains(["back-squat"]))
        #expect(mains.contains(["conventional-deadlift"]))
    }

    @Test func everyPercentBasedSlotHasAMax() {
        let plan = makePlan()
        for id in plan.percentBasedExerciseIDs {
            #expect(plan.trainingMax(for: id) > 0, "\(id)")
        }
    }

    @Test func noVariationRepeatsWithinTheWeek() {
        let days = SplitCatalog.planDays(split: SplitCatalog.all.first { $0.id == "ppl-6" }!, coreLifts: CoreLift.allCases)
        let auxes = days.flatMap(\.slots).filter { $0.role == .auxiliary }.map(\.exerciseID)
        #expect(Set(auxes).count == auxes.count)
    }

    @Test func dayTitlesLetterRepeats() {
        let ul = SplitCatalog.all.first { $0.id == "upper-lower-4" }!
        #expect(ul.dayTitles == ["Upper A", "Lower A", "Upper B", "Lower B"])
        let ppl = SplitCatalog.all.first { $0.id == "ppl-3" }!
        #expect(ppl.dayTitles == ["Push", "Pull", "Legs"])
    }
}

struct PresetTests {

    private let preset = SplitCatalog.presets.first { $0.id == "arms-chest-5" }!

    @Test func armsAndChestBuildsTheWholeWeek() {
        let days = SplitCatalog.planDays(split: preset, coreLifts: CoreLift.allCases)
        #expect(days.map(\.title) == ["Chest", "Back", "Legs", "Shoulders", "Arms"])
        // Every slot resolves from the library.
        #expect(days.map(\.slots.count) == [4, 5, 3, 4, 5])
        let mains = days.flatMap(\.slots).filter { $0.role == .main }.map(\.exerciseID)
        #expect(Set(mains) == Set(CoreLift.allCases.map(\.exerciseID)))
        #expect(days.flatMap(\.slots).filter { $0.role == .accessory }.allSatisfy { $0.sets == 2 })

        var plan = TrainingPlan(
            name: "Arms & Chest Block", splitName: preset.name, days: days, coreLifts: CoreLift.allCases,
            referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: [.squat: 150, .bench: 100, .deadlift: 180, .overheadPress: 60], increment: 2.5),
            roundingIncrement: 2.5
        )
        plan.state.trainingMaxes = plan.referenceMaxes
        let chest = PlanEngine.prescription(for: days[0], plan: plan, logs: [])
        #expect(chest.exercises.map(\.exerciseID) == ["barbell-bench-press", "incline-barbell-press", "pec-deck", "tricep-pushdown"])
        // Bench and incline get loads from the seeded maxes; accessories get two sets.
        #expect(chest.exercises.prefix(2).allSatisfy { ($0.sets.first?.targetWeight ?? 0) > 0 })
        #expect(chest.exercises.suffix(2).allSatisfy { $0.sets.count == 2 })
    }

    @Test func presetDropsLiftsThatWerentChosen() {
        let days = SplitCatalog.planDays(split: preset, coreLifts: [.bench, .overheadPress])
        let ids = days.flatMap(\.slots).map(\.exerciseID)
        #expect(!ids.contains("back-squat") && !ids.contains("conventional-deadlift"))
        #expect(ids.contains("incline-barbell-press"))
        #expect(days[2].slots.map(\.exerciseID) == ["lying-leg-curl", "standing-calf-raise"])
    }

    @Test func presetsStayOutOfTheGeneratedList() {
        #expect(!SplitCatalog.splits(daysPerWeek: 5).contains { $0.preset != nil })
    }
}

struct PrescriptionTests {

    @Test func week1SquatUsesTable() {
        let plan = makePlan()
        let day = plan.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: [])
        let squat = rx.exercises.first { $0.exerciseID == "back-squat" }!
        // 0.70 → 5 reps, RIR 3, 5 sets, 105 kg.
        #expect(squat.sets.count == 5)
        #expect(squat.sets[0].targetReps == 5)
        #expect(squat.sets[0].targetRIR == 3)
        #expect(squat.sets[0].targetWeight == 105)
    }

    @Test func variationUsesLighterTableOnSeededMax() {
        let plan = makePlan()
        let day = plan.days.first { $0.slots.contains { $0.exerciseID == "front-squat" } }!
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: [])
        let front = rx.exercises.first { $0.exerciseID == "front-squat" }!
        // Seeded 127.5 × 0.60 = 76.5 → rounds to 77.5.
        #expect(front.sets[0].targetWeight == 77.5)
        #expect(front.sets[0].targetReps == 7)
        #expect(front.sets[0].targetRIR == 3)
    }

    @Test func deloadWeeksAreFlagged() {
        var plan = makePlan()
        for week in [7, 14, 21] {
            plan.state.weekIndex = week
            #expect(plan.isDeloadWeek)
        }
        plan.state.weekIndex = 8
        #expect(!plan.isDeloadWeek)
    }

    @Test func goodSessionRaisesTrainingMax() {
        var plan = makePlan()
        let day = plan.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: [])
        let squat = rx.exercises.first { $0.exerciseID == "back-squat" }!

        // All 5 sets done, last set 2 RIR above target → +1%.
        let log = WorkoutLog(
            planID: plan.id, planDayID: day.id, weekIndex: 1, title: day.title,
            entries: [ExerciseEntryLog(
                slotID: squat.slotID, exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5,
                sets: (1...5).map { SetLog(setNumber: $0, targetReps: 5, targetRIR: 3, targetWeight: 105, reps: 5, weight: 105, rir: $0 == 5 ? 5 : 3, isCompleted: true) }
            )]
        )
        plan = PlanEngine.applyCompletedWorkout(log, to: plan)
        #expect(abs(plan.trainingMax(for: "back-squat") - 151.5) < 0.001)
        #expect(plan.state.completedDayIDsThisWeek == [day.id])
    }

    @Test func skippingEveryDayRollsTheWeek() {
        var plan = makePlan()
        for day in plan.days { plan = PlanEngine.markDayDone(day.id, in: plan) }
        #expect(plan.state.weekIndex == 2)
        #expect(plan.state.completedDayIDsThisWeek.isEmpty)
        #expect(!plan.isCompleted)
    }

    @Test func finishingWeek21CompletesThePlan() {
        var plan = makePlan()
        plan.state.weekIndex = 21
        for day in plan.days { plan = PlanEngine.markDayDone(day.id, in: plan) }
        #expect(plan.isCompleted)
    }

    @Test func accessoriesUseTheirOwnSetCount() {
        var plan = makePlan()
        let dayIndex = plan.days.firstIndex { $0.slots.contains { $0.role == .accessory } }!
        let slotIndex = plan.days[dayIndex].slots.firstIndex { $0.role == .accessory }!
        let slotID = plan.days[dayIndex].slots[slotIndex].id
        func setCount(_ sets: Int, week: Int) -> Int? {
            plan.days[dayIndex].slots[slotIndex].sets = sets
            plan.state.weekIndex = week
            let rx = PlanEngine.prescription(for: plan.days[dayIndex], plan: plan, logs: [])
            return rx.exercises.first { $0.slotID == slotID }?.sets.count
        }
        #expect(setCount(2, week: 1) == 2)
        #expect(setCount(5, week: 1) == 5)
        // Deloads drop one set but never below one.
        #expect(setCount(2, week: 7) == 1)
        #expect(setCount(1, week: 7) == 1)
    }
}

struct DoubleProgressionTests {

    private let slot = ExerciseSlot(exerciseID: "lat-pulldown", exerciseName: "Lat Pulldown", repLow: 8, repHigh: 12)

    private func log(reps: Int, weight: Double) -> WorkoutLog {
        WorkoutLog(title: "Pull", entries: [ExerciseEntryLog(
            slotID: slot.id, exerciseID: "lat-pulldown", exerciseName: "Lat Pulldown",
            sets: (1...3).map { SetLog(setNumber: $0, reps: reps, weight: weight, rir: 2, isCompleted: true) }
        )])
    }

    @Test func firstSessionAsksForWeightDiscovery() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [], increment: 2.5, isCompound: false)
        #expect(target.weight == 0)
        #expect(target.reps == 8)
    }

    @Test func toppingTheRangeAddsLoad() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [log(reps: 12, weight: 60)], increment: 2.5, isCompound: false)
        #expect(target.weight == 62.5)
        #expect(target.reps == 8)
    }

    @Test func midRangeAddsARep() {
        let target = DoubleProgression.target(slot: slot, planID: nil, logs: [log(reps: 9, weight: 60)], increment: 2.5, isCompound: false)
        #expect(target.weight == 60)
        #expect(target.reps == 10)
    }
}

struct E1RMTests {

    @Test func usesRepsToFailureChart() {
        #expect(E1RM.estimate(weight: 100, reps: 1, rir: 0) == 100)
        // 5 reps @ RIR 3 → 8 reps to failure → 78.6 %.
        let five = E1RM.estimate(weight: 100, reps: 5, rir: 3)!
        #expect(abs(five - 100 / 0.786) < 0.01)
        // 7 reps @ RIR 4 (a deload set) → 11 → still estimable but low.
        #expect(E1RM.estimate(weight: 60, reps: 7, rir: 4) != nil)
        // Too far from failure or empty → nil.
        #expect(E1RM.estimate(weight: 60, reps: 10, rir: 4) == nil)
        #expect(E1RM.estimate(weight: 0, reps: 5, rir: 0) == nil)
    }

    @Test func entryWithOnlyEasySetsHasNoEstimate() {
        let entry = ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main,
                                     sets: [SetLog(setNumber: 1, reps: 10, weight: 80, rir: 5, isCompleted: true)])
        #expect(entry.bestE1RM == nil)
    }
}

struct AdjustmentHistoryTests {

    private func main(weight: Double, reps: Int, rir: Int) -> ExerciseEntryLog {
        // Prescribed: 5 × 100 kg × 5, last set at 2 RIR.
        ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5,
                         sets: (1...5).map { SetLog(setNumber: $0, targetReps: 5, targetRIR: 2, targetWeight: 100,
                                                    reps: reps, weight: weight, rir: rir, isCompleted: true) })
    }

    @Test func loweringTheWeightDoesNotRaiseTheMax() {
        // As written: unchanged behaviour.
        #expect(PlanEngine.adjustment(for: main(weight: 100, reps: 5, rir: 2)) == 0)
        #expect(PlanEngine.adjustment(for: main(weight: 100, reps: 5, rir: 4)) == 0.01)
        // Dropped 10 kg and had 4 left: that's about 0 left at 100 kg → max goes down, not up.
        #expect(PlanEngine.effectiveRIR(for: main(weight: 90, reps: 5, rir: 4).sets[4]) == 0)
        #expect(PlanEngine.adjustment(for: main(weight: 90, reps: 5, rir: 4)) == -0.02)
        // Dropped 10 kg and it was still very easy: no penalty, no reward.
        #expect(PlanEngine.adjustment(for: main(weight: 90, reps: 5, rir: 6)) == 0)
        // Cut reps short at the planned weight.
        #expect(PlanEngine.adjustment(for: main(weight: 100, reps: 3, rir: 2)) == -0.02)
        // Went heavier at the target RIR: credit for it.
        #expect(PlanEngine.adjustment(for: main(weight: 105, reps: 5, rir: 2)) == 0.01)
    }

    @Test func realSessionWithALighterLastSetLowersTheMax() {
        // Planned 160 lb × 7 with 3 left, lifted 135 lb × 7 with 4 left.
        // Reading the raw RIR gave +0.5%. At 160 lb this set is 2 reps past failure: −2%.
        let entry = ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5,
                                     sets: (1...5).map { SetLog(setNumber: $0, targetReps: 7, targetRIR: 3, targetWeight: 160,
                                                                reps: 7, weight: 135, rir: 4, isCompleted: true) })
        #expect(PlanEngine.effectiveRIR(for: entry.sets[4]) == -2)
        #expect(PlanEngine.adjustment(for: entry) == -0.02)
    }

    @Test func onlyTheLastSetMatters() {
        // Sets 1–4 logged at RIR 0, last set 2 above target → +1%, exactly as the sheet reads it.
        let main = ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5,
                                    sets: (1...5).map { SetLog(setNumber: $0, targetRIR: 3, reps: 5, weight: 100, rir: $0 == 5 ? 5 : 0, isCompleted: true) })
        #expect(PlanEngine.adjustment(for: main) == 0.01)
        let accessory = ExerciseEntryLog(exerciseID: "lat-pulldown", exerciseName: "Lat Pulldown",
                                         sets: [SetLog(setNumber: 1, reps: 10, weight: 60, rir: 2, isCompleted: true)])
        #expect(PlanEngine.adjustment(for: accessory) == nil)
    }

    @Test func deloadWeekUsesSheetValuesAndStillAdjusts() {
        var plan = makePlan()
        plan.state.weekIndex = 7
        let day = plan.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: [])
        let squat = rx.exercises.first { $0.exerciseID == "back-squat" }!
        #expect(squat.sets[0].targetWeight == 90)   // 0.60 × 150
        #expect(squat.sets[0].targetReps == 7)
        #expect(squat.sets[0].targetRIR == 3)

        // Week-8 TM formula in the sheet reads week 7's last set like any other week.
        let log = WorkoutLog(planID: plan.id, planDayID: day.id, weekIndex: 7, isDeload: true, title: day.title,
                             entries: [ExerciseEntryLog(slotID: squat.slotID, exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5,
                                                        sets: (1...5).map { SetLog(setNumber: $0, targetRIR: 3, reps: 7, weight: 90, rir: 6, isCompleted: true) })])
        plan = PlanEngine.applyCompletedWorkout(log, to: plan)
        #expect(abs(plan.trainingMax(for: "back-squat") - 152.25) < 0.001)   // +1.5% for 3 above target
    }

    @Test func sinceStartMeasuresFromTheMaxBeforeTheFirstSession() {
        func squatLog(day: Double, trainingMax: Double?) -> WorkoutLog {
            WorkoutLog(title: "Lower A", startedAt: Date(timeIntervalSince1970: day * 86_400),
                       entries: [ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5, trainingMax: trainingMax,
                                                  sets: (1...5).map { SetLog(setNumber: $0, targetRIR: 3, reps: 5, weight: 100, rir: $0 == 5 ? 5 : 3, isCompleted: true) })])
        }
        // Newest first, like AppStore; the oldest log predates stored training maxes.
        let logs = [squatLog(day: 14, trainingMax: 141.4), squatLog(day: 7, trainingMax: 140), squatLog(day: 0, trainingMax: nil)]
        #expect(Metrics.trainingMaxStart(exerciseID: "back-squat", logs: logs) == 140)
        // The series' first point is already after that session's +1%.
        #expect(abs((Metrics.trainingMaxSeries(exerciseID: "back-squat", logs: logs).first?.value ?? 0) - 141.4) < 0.001)
        #expect(Metrics.trainingMaxStart(exerciseID: "bench-press", logs: logs) == nil)
    }
}

struct SheetTableTests {

    // Straight from the SBS sheet's Setup tab (week: intensity, reps, last-set RIR).
    private let main: [(Double, Int, Int)] = [
        (0.70, 5, 3), (0.75, 4, 2), (0.80, 3, 2), (0.725, 5, 3), (0.775, 4, 2), (0.825, 3, 2), (0.60, 7, 3),
        (0.75, 4, 2), (0.80, 3, 2), (0.85, 2, 1), (0.775, 4, 2), (0.825, 3, 2), (0.875, 2, 1), (0.60, 7, 3),
        (0.80, 3, 2), (0.85, 2, 1), (0.90, 1, 1), (0.85, 2, 1), (0.90, 1, 1), (0.95, 1, 1), (0.60, 7, 3),
    ]
    private let auxiliary: [(Double, Int, Int)] = [
        (0.60, 7, 3), (0.65, 6, 3), (0.70, 5, 3), (0.625, 7, 3), (0.675, 6, 3), (0.725, 5, 3), (0.50, 8, 3),
        (0.65, 6, 3), (0.70, 5, 3), (0.75, 4, 2), (0.675, 6, 3), (0.725, 5, 3), (0.775, 4, 2), (0.50, 8, 3),
        (0.70, 5, 3), (0.75, 4, 2), (0.80, 3, 2), (0.75, 4, 2), (0.80, 3, 2), (0.85, 2, 1), (0.50, 8, 3),
    ]

    @Test func everyWeekMatchesTheSheet() {
        for (index, row) in main.enumerated() {
            let rx = PlanEngine.weekRx(role: .main, week: index + 1)
            #expect(abs(rx.intensity - row.0) < 0.0001 && rx.reps == row.1 && rx.rir == row.2 && rx.sets == 5, "main week \(index + 1)")
        }
        for (index, row) in auxiliary.enumerated() {
            let rx = PlanEngine.weekRx(role: .auxiliary, week: index + 1)
            #expect(abs(rx.intensity - row.0) < 0.0001 && rx.reps == row.1 && rx.rir == row.2 && rx.sets == 5, "aux week \(index + 1)")
        }
    }

    @Test func sheetExampleWeights() {
        // Quick Setup example: squat 490 → week 1 342.5, week 2 367.5, week 3 392.5, week 4 355 (rounded to 2.5).
        let plan = TrainingPlan(name: "Sheet", days: [], coreLifts: [.squat], referenceMaxes: ["back-squat": 490], roundingIncrement: 2.5)
        for (week, expected) in [(1, 342.5), (2, 367.5), (3, 392.5), (4, 355.0)] {
            let rx = PlanEngine.weekRx(role: .main, week: week)
            #expect(LoadRounding.round(plan.trainingMax(for: "back-squat") * rx.intensity, increment: 2.5) == expected)
        }
        // Single @ RPE 8 entry: 441 @8 → 490 max.
        #expect(abs(441 / PlanEngine.singleAtRPE8Ratio - 490) < 0.001)
    }

    @Test func classicLayoutTitlesDaysByLift() {
        let split = SplitCatalog.all.first { $0.id == "classic-4" }!
        let days = SplitCatalog.planDays(split: split, coreLifts: CoreLift.allCases)
        #expect(days.map(\.title) == ["Squat Day", "Deadlift Day", "Bench Press Day", "Overhead Press Day"])
        #expect(days.allSatisfy { day in day.slots.filter { $0.role != .accessory }.count == 3 })
    }
}

struct LibraryTests {

    @Test func idsAreUniqueAndVariationsExist() {
        let ids = ExerciseLibrary.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for lift in CoreLift.allCases {
            #expect(ExerciseLibrary.find(lift.exerciseID) != nil)
            for variation in lift.variations {
                #expect(ExerciseLibrary.find(variation.exerciseID) != nil, "\(variation.exerciseID)")
            }
        }
    }

    @Test func accessoryPicksExist() {
        let needs: [AccessoryNeed] = [.horizontalPull, .verticalPull, .chest, .sideDelts, .rearDelts, .biceps, .triceps,
                                      .quads, .hamstrings, .glutes, .calves, .abs, .traps, .forearms]
        for need in needs {
            for id in need.picks { #expect(ExerciseLibrary.find(id) != nil, "\(id)") }
        }
    }
}

struct GymMathTests {

    @Test func warmUpRampStopsBelowWorkingWeight() {
        let steps = WarmUp.steps(workingWeight: 100, bar: 20, increment: 2.5)
        #expect(steps.map(\.weight) == [20, 50, 70, 85])
        #expect(steps.map(\.reps) == [8, 5, 3, 1])
        // Light working weight: only the steps that stay under it.
        #expect(WarmUp.steps(workingWeight: 40, bar: 20, increment: 2.5).map(\.weight) == [20, 27.5, 35])
        #expect(WarmUp.steps(workingWeight: 20, bar: 20, increment: 2.5).isEmpty)
    }

    @Test func platesPerSide() {
        #expect(Plates.perSide(total: 100, bar: 20, plates: Plates.available(for: .kg)) == [20, 20])
        #expect(Plates.perSide(total: 102.5, bar: 20, plates: Plates.available(for: .kg)) == [20, 20, 1.25])
        #expect(Plates.perSide(total: 20, bar: 20, plates: Plates.available(for: .kg)) == [])
        #expect(Plates.perSide(total: 101, bar: 20, plates: Plates.available(for: .kg)) == nil)
        #expect(Plates.perSide(total: 135, bar: 45, plates: Plates.available(for: .lb)) == [45])
        #expect(Plates.text([]) == "empty bar")
    }

    @Test func unitConversionRoundTrips() {
        let lb = UnitConversion.convert(100, from: .kg, to: .lb)
        #expect(abs(lb - 220.46) < 0.01)
        #expect(abs(UnitConversion.convert(lb, from: .lb, to: .kg) - 100) < 0.0001)
        #expect(UnitConversion.convert(80, from: .kg, to: .kg) == 80)
    }

    @Test func summaryReportsMaxChangesAndRecords() {
        var before = makePlan()
        let day = before.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        let rx = PlanEngine.prescription(for: day, plan: before, logs: [])
        let squat = rx.exercises.first { $0.exerciseID == "back-squat" }!
        let log = WorkoutLog(
            planID: before.id, planDayID: day.id, weekIndex: 1, title: day.title,
            startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 3_600),
            entries: [ExerciseEntryLog(
                slotID: squat.slotID, exerciseID: "back-squat", exerciseName: "Back Squat", role: .main, plannedSets: 5, trainingMax: 150,
                sets: (1...5).map { SetLog(setNumber: $0, targetReps: 5, targetRIR: 3, targetWeight: 105, reps: 5, weight: 105, rir: $0 == 5 ? 5 : 3, isCompleted: true) }
            )]
        )
        before.state.trainingMaxes["back-squat"] = 150
        let after = PlanEngine.applyCompletedWorkout(log, to: before)

        // An earlier, weaker session makes this one a new best.
        let earlier = WorkoutLog(title: "Lower A", startedAt: Date().addingTimeInterval(-7 * 86_400),
                                 entries: [ExerciseEntryLog(exerciseID: "back-squat", exerciseName: "Back Squat", role: .main,
                                                            sets: [SetLog(setNumber: 1, reps: 5, weight: 100, rir: 3, isCompleted: true)])])
        let summary = SessionSummary.build(log: log, before: before, after: after, previousLogs: [earlier])
        #expect(summary.maxChanges.count == 1)
        #expect(abs((summary.maxChanges.first?.after ?? 0) - 151.5) < 0.001)
        #expect(abs((summary.maxChanges.first?.percent ?? 0) - 1.0) < 0.001)
        #expect(summary.records.map(\.id) == ["back-squat"])
        #expect(summary.durationMinutes == 60)

        // No previous sessions: nothing to beat, so no record is claimed.
        #expect(SessionSummary.build(log: log, before: before, after: after, previousLogs: []).records.isEmpty)
    }

    @Test func csvHasOneRowPerSet() {
        let log = WorkoutLog(weekIndex: 2, title: "Push, \"A\"",
                             entries: [ExerciseEntryLog(exerciseID: "barbell-bench-press", exerciseName: "Barbell Bench Press", role: .main,
                                                        sets: (1...3).map { SetLog(setNumber: $0, reps: 5, weight: 80, rir: 2, isCompleted: true) })])
        let lines = WorkoutExport.csv(logs: [log], unit: .kg).split(separator: "\n")
        #expect(lines.count == 4)
        #expect(lines[0].hasPrefix("date,workout,week,exercise"))
        #expect(lines[1].contains("\"Push, \"\"A\"\"\""))
    }
}

struct SchedulingTests {

    @Test func suggestedDayPrefersTodaysWeekday() {
        var plan = makePlan()   // Upper A, Lower A, Upper B, Lower B
        let weekdays = Weekday.defaults(count: 4)   // Mon Tue Thu Fri
        for i in plan.days.indices { plan.days[i].weekday = weekdays[i] }

        // A Thursday: Upper B is scheduled, even though Upper A is still unfinished.
        let thursday = Calendar.current.nextDate(after: Date(), matching: DateComponents(weekday: 5), matchingPolicy: .nextTime)!
        #expect(plan.suggestedDay(on: thursday)?.title == "Upper B")
        #expect(!plan.isRestDay(on: thursday))

        // A Sunday: nothing scheduled, fall back to the next unfinished day and call it a rest day.
        let sunday = Calendar.current.nextDate(after: Date(), matching: DateComponents(weekday: 1), matchingPolicy: .nextTime)!
        #expect(plan.suggestedDay(on: sunday)?.title == "Upper A")
        #expect(plan.isRestDay(on: sunday))

        // Once Upper B is done, Thursday falls back too.
        plan = PlanEngine.markDayDone(plan.days[2].id, in: plan)
        #expect(plan.suggestedDay(on: thursday)?.title == "Upper A")
    }

    @Test func weekdayDefaultsSpreadRestDays() {
        #expect(Weekday.defaults(count: 3) == [2, 4, 6])
        #expect(Weekday.defaults(count: 4) == [2, 3, 5, 6])
        #expect(Weekday.defaults(count: 6).count == 6)
        #expect(Weekday.short(2).isEmpty == false)
    }
}

struct OrderingTests {

    private func log(day: Double) -> WorkoutLog {
        WorkoutLog(title: "d\(Int(day))", startedAt: Date(timeIntervalSince1970: day * 86_400), entries: [])
    }

    @Test func chronologicalHandlesAnyInputOrder() {
        let newestFirst = [log(day: 3), log(day: 2), log(day: 1)]
        #expect(newestFirst.chronological.map(\.title) == ["d1", "d2", "d3"])
        #expect(newestFirst.newestFirst.map(\.title) == ["d3", "d2", "d1"])
        let shuffled = [log(day: 2), log(day: 3), log(day: 1)]
        #expect(shuffled.chronological.map(\.title) == ["d1", "d2", "d3"])
        #expect([WorkoutLog]().chronological.isEmpty)
        #expect([log(day: 1)].newestFirst.count == 1)
    }
}
