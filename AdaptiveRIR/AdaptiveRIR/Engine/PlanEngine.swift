//
//  PlanEngine.swift
//  AdaptiveRIR
//
//  Computes each workout's prescription and applies post-workout progression.
//  Core and variation lifts run on the SBS-style 21-week percent table with
//  last-set-RIR auto-regulation of the training max; accessories use double
//  progression inside a rep range.
//

import Foundation

enum PlanEngine {

    // MARK: - Week table

    struct WeekRx {
        let intensity: Double
        let reps: Int
        let rir: Int
        let sets: Int
    }

    /// Entering a single at RPE 8 instead of a 1RM: max = single ÷ 0.9 (sheet: "Single @8 percentage").
    static let singleAtRPE8Ratio = 0.9

    /// 21-week intensities for core lifts (3 blocks × 7 weeks, week 7 deload),
    /// verbatim from the SBS "last set RIR" sheet. Reps per set and the
    /// last-set RIR target are functions of intensity, also from the sheet.
    static let mainIntensities: [Double] = [
        0.70, 0.75, 0.80, 0.725, 0.775, 0.825, 0.60,
        0.75, 0.80, 0.85, 0.775, 0.825, 0.875, 0.60,
        0.80, 0.85, 0.90, 0.85, 0.90, 0.95, 0.60,
    ]

    /// Variation lifts sit 10 points lighter all cycle.
    static let auxiliaryIntensities: [Double] = [
        0.60, 0.65, 0.70, 0.625, 0.675, 0.725, 0.50,
        0.65, 0.70, 0.75, 0.675, 0.725, 0.775, 0.50,
        0.70, 0.75, 0.80, 0.75, 0.80, 0.85, 0.50,
    ]

    static func repTarget(intensity: Double) -> Int {
        switch intensity {
        case ..<0.60: return 8
        case ..<0.65: return 7
        case ..<0.70: return 6
        case ..<0.75: return 5
        case ..<0.80: return 4
        case ..<0.85: return 3
        case ..<0.90: return 2
        default: return 1
        }
    }

    static func rirTarget(intensity: Double) -> Int {
        switch intensity {
        case ..<0.75: return 3
        case ..<0.85: return 2
        case ..<0.975: return 1
        default: return 0
        }
    }

    static func weekRx(role: SlotRole, week: Int) -> WeekRx {
        let table = role == .main ? mainIntensities : auxiliaryIntensities
        let intensity = table[min(max(week - 1, 0), table.count - 1)]
        return WeekRx(intensity: intensity, reps: repTarget(intensity: intensity), rir: rirTarget(intensity: intensity), sets: 5)
    }

    // MARK: - Auto-regulation (SBS last-set RIR)

    /// Training-max change from the last set's RIR and the sets completed.
    ///
    /// - 2+ sets short: −5%
    /// - 1 set short, or last set below target RIR: −2%
    /// - on target: 0
    /// - 1 / 2 / 3 / 4 / 5+ RIR above target: +0.5 / +1 / +1.5 / +2 / +3%
    static func trainingMaxAdjustment(lastSetRIR: Int, targetRIR: Int, setsCompleted: Int, setsPlanned: Int) -> Double {
        let setsDelta = setsCompleted - setsPlanned
        if setsDelta <= -2 { return -0.05 }
        if setsDelta == -1 { return -0.02 }

        let rirDelta = lastSetRIR - targetRIR
        if rirDelta < 0 { return -0.02 }
        switch rirDelta {
        case 0: return 0
        case 1: return 0.005
        case 2: return 0.01
        case 3: return 0.015
        case 4: return 0.02
        default: return 0.03
        }
    }

    /// The RIR the last set would have had at the prescribed weight and reps.
    ///
    /// The table assumes the set was done as written. When the lifter changed
    /// the weight or the reps, the raw RIR means something else: 90 kg with
    /// 4 left is a worse day than the planned 100 kg with 2 left, not a
    /// better one. Convert through Epley: reps-to-failure at the weight
    /// lifted gives an e1RM, and that e1RM gives reps-to-failure at the
    /// weight planned.
    static func effectiveRIR(for set: SetLog) -> Int {
        guard set.targetWeight > 0, set.weight > 0, set.targetReps > 0,
              abs(set.weight - set.targetWeight) > 0.001 || set.reps != set.targetReps else { return set.rir }
        let e1RM = set.weight * (1 + Double(set.reps + set.rir) / 30)
        let repsToFailureAtTarget = 30 * (e1RM / set.targetWeight - 1)
        return Int((repsToFailureAtTarget - Double(set.targetReps)).rounded())
    }

    /// Training-max change a logged percent-based entry produced; nil when
    /// nothing was completed or it's an accessory. The sheet applies the
    /// same table every week, deloads included.
    static func adjustment(for entry: ExerciseEntryLog) -> Double? {
        guard entry.role != .accessory, let lastSet = entry.completedSets.last else { return nil }
        return trainingMaxAdjustment(
            lastSetRIR: effectiveRIR(for: lastSet), targetRIR: lastSet.targetRIR,
            setsCompleted: entry.completedSets.count, setsPlanned: entry.plannedSets ?? entry.sets.count
        )
    }

    // MARK: - Hand-edited maxes

    /// Largest weight any field in the app accepts.
    static let maximumWeight = 99_999.0

    /// The plan with one training max set by hand (and its reference max, so
    /// the cycle's delta restarts), or nil when the value can't be a max:
    /// zero, negative, not finite ("inf" parses as a Double) or absurdly large.
    static func settingMax(_ value: Double, for exerciseID: String, in plan: TrainingPlan) -> TrainingPlan? {
        guard value.isFinite, value > 0, value <= maximumWeight else { return nil }
        var updated = plan
        updated.state.trainingMaxes[exerciseID] = value
        updated.referenceMaxes[exerciseID] = value
        return updated
    }

    // MARK: - Seeding

    /// Reference maxes for a plan: the entered core-lift 1RMs plus each
    /// variation seeded at its ratio of the parent lift.
    static func seedReferenceMaxes(coreMaxes: [CoreLift: Double], increment: Double) -> [String: Double] {
        var result: [String: Double] = [:]
        for (lift, oneRM) in coreMaxes where oneRM > 0 {
            result[lift.exerciseID] = oneRM
            for variation in lift.variations {
                result[variation.exerciseID] = LoadRounding.round(oneRM * variation.ratio, increment: increment)
            }
        }
        return result
    }

    // MARK: - Prescription

    /// - Parameter bar: weight of the empty barbell. A percent-based barbell
    ///   lift is never prescribed lighter than it (a 30 kg lifter's deload
    ///   would otherwise ask for 17.5 kg on a 20 kg bar); 0 turns the floor off.
    static func prescription(for day: PlanDay, plan: TrainingPlan, logs: [WorkoutLog], bar: Double = 0) -> WorkoutPrescription {
        let week = plan.state.weekIndex
        let isDeload = plan.isDeloadWeek

        let exercises: [ExercisePrescription] = day.slots.map { slot in
            switch slot.role {
            case .main, .auxiliary:
                let rx = weekRx(role: slot.role, week: week)
                let trainingMax = plan.trainingMax(for: slot.exerciseID)
                let planned = LoadRounding.round(trainingMax * rx.intensity, increment: plan.roundingIncrement)
                // No max yet means "pick a weight" (0), not "load the bar".
                let isBarbell = ExerciseLibrary.find(slot.exerciseID)?.equipment == .barbell
                let load = trainingMax > 0 && isBarbell ? max(planned, bar) : planned
                let sets = (1...rx.sets).map {
                    SetPrescription(setNumber: $0, targetReps: rx.reps, targetRIR: rx.rir, targetWeight: load)
                }
                let percent = Int((rx.intensity * 100).rounded())
                let maxText = WeightFormat.string(trainingMax)
                let floorNote = load > planned ? " That's lighter than the empty bar, so it stays at the bar." : ""
                return ExercisePrescription(
                    slotID: slot.id, exerciseID: slot.exerciseID, exerciseName: slot.exerciseName, role: slot.role,
                    sets: sets, repRangeText: "\(rx.reps)",
                    guidance: (isDeload
                        ? "Deload — \(percent)% of your \(maxText) training max. Straight sets; rate only your last set."
                        : "\(percent)% of your \(maxText) training max. Rate only the last set — it sets next week's load.") + floorNote
                )

            case .accessory:
                let setCount = max(1, slot.sets - (isDeload ? 1 : 0))
                let isCompound = ExerciseLibrary.find(slot.exerciseID)?.mechanic == .compound
                let target = DoubleProgression.target(slot: slot, planID: plan.id, logs: logs, increment: plan.roundingIncrement, isCompound: isCompound)
                let rir = isDeload ? 3 : 2
                let sets = (1...setCount).map {
                    SetPrescription(setNumber: $0, targetReps: target.reps, targetRIR: rir, targetWeight: target.weight)
                }
                return ExercisePrescription(
                    slotID: slot.id, exerciseID: slot.exerciseID, exerciseName: slot.exerciseName, role: .accessory,
                    sets: sets, repRangeText: "\(slot.repLow)–\(slot.repHigh)", guidance: target.guidance
                )
            }
        }

        return WorkoutPrescription(planID: plan.id, planDayID: day.id, weekIndex: week, title: day.title, isDeload: isDeload, exercises: exercises)
    }

    // MARK: - Progression

    /// Apply a finished workout: adjust training maxes, mark the day done,
    /// roll the week when every day is in.
    static func applyCompletedWorkout(_ log: WorkoutLog, to plan: TrainingPlan) -> TrainingPlan {
        var updated = plan
        for entry in log.entries {
            guard let delta = PlanEngine.adjustment(for: entry), delta != 0 else { continue }
            let current = plan.trainingMax(for: entry.exerciseID)
            guard current > 0 else { continue }
            updated.state.trainingMaxes[entry.exerciseID] = current * (1 + delta)
        }
        if let dayID = log.planDayID {
            updated = markDayDone(dayID, in: updated)
        }
        return updated
    }

    /// Mark a day complete without a log (skipped session) and roll the week if needed.
    static func markDayDone(_ dayID: UUID, in plan: TrainingPlan) -> TrainingPlan {
        var updated = plan
        if !updated.state.completedDayIDsThisWeek.contains(dayID) {
            updated.state.completedDayIDsThisWeek.append(dayID)
        }
        if updated.state.completedDayIDsThisWeek.count >= updated.days.count {
            updated.state.weekIndex += 1
            updated.state.completedDayIDsThisWeek = []
            if updated.state.weekIndex > updated.totalWeeks {
                updated.isCompleted = true
            }
        }
        return updated
    }
}

// MARK: - Double Progression (accessories)

enum DoubleProgression {

    struct Target {
        var weight: Double
        var reps: Int
        var guidance: String
    }

    /// Most recent logged performance of an exercise within a plan.
    static func lastEntry(exerciseID: String, planID: UUID?, logs: [WorkoutLog]) -> ExerciseEntryLog? {
        logs
            .newestFirst
            .lazy
            .filter { planID == nil || $0.planID == planID }
            .compactMap { log in log.entries.first { $0.exerciseID == exerciseID && !$0.completedSets.isEmpty } }
            .first
    }

    /// Work up the rep range at a weight; once every set hits the top, add
    /// load and restart at the bottom. Bodyweight movements (pull-ups, dips)
    /// are logged at 0 and climb the same way; topping the range adds a first
    /// small load (a belt or vest) instead of asking for a weight to pick.
    static func target(slot: ExerciseSlot, planID: UUID?, logs: [WorkoutLog], increment: Double, isCompound: Bool) -> Target {
        let firstTime = Target(weight: 0, reps: slot.repLow, guidance: "First time — pick a weight you can lift \(slot.repLow) times with 2 reps in reserve.")
        let isBodyweight = ExerciseLibrary.find(slot.exerciseID)?.equipment == .bodyweight
        guard let last = lastEntry(exerciseID: slot.exerciseID, planID: planID, logs: logs),
              let topWeight = last.completedSets.map(\.weight).max(),
              topWeight > 0 || isBodyweight else {
            return firstTime
        }

        let workingSets = last.completedSets.filter { $0.weight >= topWeight * 0.95 }
        let minReps = workingSets.map(\.reps).min() ?? 0
        let atBodyweight = topWeight <= 0

        if minReps >= slot.repHigh {
            if atBodyweight {
                return Target(weight: increment, reps: slot.repLow, guidance: "You topped the range at bodyweight — add a little weight (belt or vest) and build back from \(slot.repLow) reps.")
            }
            let step = increment * (isCompound ? 2 : 1)
            return Target(weight: topWeight + step, reps: slot.repLow, guidance: "You topped the range last time — load goes up, build back from \(slot.repLow) reps.")
        }
        let reps = min(minReps + 1, slot.repHigh)
        return Target(weight: topWeight, reps: reps, guidance: atBodyweight
            ? "Bodyweight — aim for at least \(reps) reps per set."
            : "Same load as last time — aim for at least \(reps) reps per set.")
    }
}
