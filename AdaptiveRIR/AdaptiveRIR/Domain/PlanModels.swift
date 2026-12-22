//
//  PlanModels.swift
//  AdaptiveRIR
//
//  Training plan domain. A plan is a template (days + exercise slots) plus
//  mutable state (training maxes, week position). The engine computes each
//  workout's prescription on demand from template + state + logs.
//

import Foundation

// MARK: - Core Lifts

/// The competition-style lifts a plan is built around. The user picks any
/// subset and enters a 1RM for each; everything else derives from these.
enum CoreLift: String, Codable, CaseIterable, Identifiable {
    case squat, bench, deadlift, overheadPress = "ohp"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .squat: return "Squat"
        case .bench: return "Bench Press"
        case .deadlift: return "Deadlift"
        case .overheadPress: return "Overhead Press"
        }
    }

    var exerciseID: String {
        switch self {
        case .squat: return "back-squat"
        case .bench: return "barbell-bench-press"
        case .deadlift: return "conventional-deadlift"
        case .overheadPress: return "overhead-press"
        }
    }

    /// Variation lifts that run on percentages seeded from this lift's 1RM.
    /// Ratio = variation training max ÷ parent 1RM, set a little under the
    /// SBS sheet's example maxes ("when in doubt, estimate low").
    var variations: [(exerciseID: String, ratio: Double)] {
        switch self {
        case .squat:
            return [("front-squat", 0.85), ("paused-squat", 0.92), ("tempo-squat", 0.85)]
        case .bench:
            return [("incline-barbell-press", 0.85), ("close-grip-bench-press", 0.92), ("spoto-press", 0.92)]
        case .deadlift:
            return [("sumo-deadlift", 0.95), ("deficit-deadlift", 0.90), ("paused-deadlift", 0.88)]
        case .overheadPress:
            return [("push-press", 1.20), ("seated-barbell-press", 0.90)]
        }
    }

    /// Core lift whose 1RM seeds a given percent-based exercise, if any.
    static func parent(of exerciseID: String) -> CoreLift? {
        allCases.first { lift in
            lift.exerciseID == exerciseID || lift.variations.contains { $0.exerciseID == exerciseID }
        }
    }

    static func ratio(for exerciseID: String) -> Double {
        guard let parent = parent(of: exerciseID) else { return 1 }
        return parent.variations.first { $0.exerciseID == exerciseID }?.ratio ?? 1
    }
}

// MARK: - Slot Role

enum SlotRole: String, Codable {
    case main       // core lift, percent-based, drives the training max
    case auxiliary  // variation lift, percent-based off its own seeded max
    case accessory  // double progression in a rep range
}

// MARK: - Exercise Slot (template)

struct ExerciseSlot: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var exerciseID: String
    var exerciseName: String        // denormalized so custom exercises stay readable
    var role: SlotRole = .accessory
    var repLow: Int = 8
    var repHigh: Int = 12
    var sets: Int = 3               // accessories only; percent-based slots use the week table
}

// MARK: - Plan Day (template)

struct PlanDay: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var slots: [ExerciseSlot]
    /// Calendar weekday (1 = Sunday … 7 = Saturday) this day is meant for; nil = any day.
    var weekday: Int?
}

enum Weekday {
    /// "Mon", "Tue" … for a calendar weekday number.
    static func short(_ weekday: Int) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
    }

    static func long(_ weekday: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
    }

    static func today(_ date: Date = Date()) -> Int {
        Calendar.current.component(.weekday, from: date)
    }

    /// Sensible defaults by training frequency, starting Monday with rest
    /// days spread out: 2 → Mon/Thu, 3 → Mon/Wed/Fri, 4 → Mon/Tue/Thu/Fri, …
    static func defaults(count: Int) -> [Int] {
        let mon = 2, tue = 3, wed = 4, thu = 5, fri = 6, sat = 7, sun = 1
        switch count {
        case 1: return [mon]
        case 2: return [mon, thu]
        case 3: return [mon, wed, fri]
        case 4: return [mon, tue, thu, fri]
        case 5: return [mon, tue, wed, thu, fri]
        case 6: return [mon, tue, wed, thu, fri, sat]
        default: return [mon, tue, wed, thu, fri, sat, sun]
        }
    }
}

// MARK: - Plan State (mutated as training progresses)

struct PlanState: Codable, Hashable {
    /// 1-based week the lifter is currently in.
    var weekIndex: Int = 1
    /// IDs of plan days completed (or skipped) in the current week.
    var completedDayIDsThisWeek: [UUID] = []
    /// Current training max per percent-based exerciseID, auto-regulated.
    var trainingMaxes: [String: Double] = [:]
}

// MARK: - Training Plan

struct TrainingPlan: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var createdAt: Date = Date()
    var splitName: String = ""
    var days: [PlanDay]
    var coreLifts: [CoreLift] = []
    /// 1RM the user entered per core lift exerciseID, plus seeded variation maxes.
    var referenceMaxes: [String: Double] = [:]
    var roundingIncrement: Double = 2.5
    var totalWeeks: Int = 21
    var blockSize: Int = 7          // deload on the last week of each block
    var state: PlanState = PlanState()
    var isCompleted: Bool = false

    var isDeloadWeek: Bool { blockSize > 0 && state.weekIndex % blockSize == 0 }

    func isDeload(week: Int) -> Bool { blockSize > 0 && week % blockSize == 0 }

    /// The next day in the current week the lifter hasn't logged yet.
    var nextDay: PlanDay? {
        days.first { !state.completedDayIDsThisWeek.contains($0.id) }
    }

    /// The day to offer on a given date: an unfinished day scheduled for
    /// that weekday if there is one, otherwise the next unfinished day.
    func suggestedDay(on date: Date = Date()) -> PlanDay? {
        let weekday = Weekday.today(date)
        return days.first { $0.weekday == weekday && !state.completedDayIDsThisWeek.contains($0.id) } ?? nextDay
    }

    /// True when the suggested day is not scheduled for today (a rest day by the plan's calendar).
    func isRestDay(on date: Date = Date()) -> Bool {
        guard let day = suggestedDay(on: date), let weekday = day.weekday else { return false }
        return weekday != Weekday.today(date)
    }

    var daysRemainingThisWeek: Int {
        max(0, days.count - state.completedDayIDsThisWeek.count)
    }

    /// Percent-based exercise IDs in plan order (core lifts first).
    var percentBasedExerciseIDs: [String] {
        var seen = Set<String>()
        let mains = days.flatMap(\.slots).filter { $0.role == .main }.map(\.exerciseID)
        let auxes = days.flatMap(\.slots).filter { $0.role == .auxiliary }.map(\.exerciseID)
        return (mains + auxes).filter { seen.insert($0).inserted }
    }

    func trainingMax(for exerciseID: String) -> Double {
        state.trainingMaxes[exerciseID] ?? referenceMaxes[exerciseID] ?? 0
    }
}

// MARK: - Workout Prescription (computed per session)

struct SetPrescription: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var setNumber: Int
    var targetReps: Int
    var targetRIR: Int
    var targetWeight: Double     // 0 means "pick a weight" (no history yet)
}

struct ExercisePrescription: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var slotID: UUID
    var exerciseID: String
    var exerciseName: String
    var role: SlotRole
    var sets: [SetPrescription]
    var repRangeText: String     // "5" for percent work, "8–12" for accessories
    var guidance: String         // one coaching line for this session
}

struct WorkoutPrescription: Codable, Hashable {
    var planID: UUID
    var planDayID: UUID
    var weekIndex: Int
    var title: String
    var isDeload: Bool
    var exercises: [ExercisePrescription]
}

// MARK: - Workout Log

struct SetLog: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var setNumber: Int
    var targetReps: Int = 0
    var targetRIR: Int = 0
    var targetWeight: Double = 0
    var reps: Int = 0
    var weight: Double = 0
    var rir: Int = 2
    var isCompleted: Bool = false
}

struct ExerciseEntryLog: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var slotID: UUID?
    var exerciseID: String
    var exerciseName: String
    var role: SlotRole = .accessory
    /// Sets the prescription asked for; nil on freestyle entries or old logs.
    var plannedSets: Int?
    /// Training max this session's loads were computed from (percent-based lifts).
    var trainingMax: Double?
    var sets: [SetLog]
    var notes: String = ""

    var completedSets: [SetLog] { sets.filter(\.isCompleted) }

    /// Estimated 1RM from the best completed set that was close enough to
    /// failure to be informative; nil otherwise.
    var bestE1RM: Double? {
        completedSets.compactMap { E1RM.estimate(weight: $0.weight, reps: $0.reps, rir: $0.rir) }.max()
    }
}

struct WorkoutLog: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var planID: UUID?
    var planDayID: UUID?
    var weekIndex: Int?
    var isDeload: Bool?
    var title: String
    var startedAt: Date = Date()
    var endedAt: Date?
    var entries: [ExerciseEntryLog]
    var notes: String = ""
    /// Unit the weights were entered in ("kg" / "lb"); nil on old logs.
    var unit: String?
    /// From Apple Health during the session, when a heart-rate source was streaming.
    var averageHeartRate: Double?
    var maxHeartRate: Double?

    /// The same log with every weight expressed in `target`, for display
    /// after a unit switch. Stored logs are never rewritten.
    func converted(to target: WeightUnit) -> WorkoutLog {
        guard let raw = unit, let source = WeightUnit(rawValue: raw), source != target else { return self }
        var copy = self
        copy.unit = target.rawValue
        let convert = { (value: Double) in (UnitConversion.convert(value, from: source, to: target) * 2).rounded() / 2 }
        for e in copy.entries.indices {
            copy.entries[e].trainingMax = copy.entries[e].trainingMax.map(convert)
            for s in copy.entries[e].sets.indices {
                copy.entries[e].sets[s].weight = convert(copy.entries[e].sets[s].weight)
                copy.entries[e].sets[s].targetWeight = convert(copy.entries[e].sets[s].targetWeight)
            }
        }
        return copy
    }

    /// Working sets contributed to a muscle in this session
    /// (direct work counts fully, secondary work counts half).
    func effectiveSets(for muscle: MuscleGroup, customs: [ExerciseDefinition] = []) -> Double {
        entries.reduce(0) { total, entry in
            guard let def = ExerciseLibrary.find(entry.exerciseID) ?? customs.first(where: { $0.id == entry.exerciseID }) else { return total }
            return total + Double(entry.completedSets.count) * def.volumeContribution(to: muscle)
        }
    }

    var totalVolume: Double {
        entries.flatMap(\.completedSets).reduce(0) { $0 + $1.weight * Double($1.reps) }
    }

    var totalCompletedSets: Int {
        entries.reduce(0) { $0 + $1.completedSets.count }
    }
}

// MARK: - e1RM

enum E1RM {
    /// Percent of 1RM for a set taken N reps from failure (reps + RIR), from
    /// the RTS/Tuchscherer chart. Beyond 12 the estimate is guesswork, so a
    /// set that far from failure contributes nothing.
    static let percentByRepsToFailure: [Int: Double] = [
        1: 1.000, 2: 0.955, 3: 0.922, 4: 0.892, 5: 0.863, 6: 0.837,
        7: 0.811, 8: 0.786, 9: 0.762, 10: 0.739, 11: 0.717, 12: 0.694,
    ]

    /// Estimated 1RM from a set, or nil when the set is too far from failure
    /// (or too light) to say anything useful.
    static func estimate(weight: Double, reps: Int, rir: Int) -> Double? {
        guard weight > 0, reps > 0 else { return nil }
        guard let percent = percentByRepsToFailure[reps + max(0, rir)] else { return nil }
        return weight / percent
    }
}

// MARK: - Weight Rounding

enum LoadRounding {
    /// The nearest multiple of `increment`, halves up.
    ///
    /// The quotient is snapped to nine decimals first. Intensities like 0.7
    /// aren't exact in binary, so 87.5 kg × 0.7 (exactly 61.25, halfway between
    /// the 60 and 62.5 kg loads) arrives as 61.2499… and used to round down to
    /// the lighter load, a plate step below the sheet.
    static func round(_ weight: Double, increment: Double) -> Double {
        guard increment > 0 else { return weight }
        let steps = (weight / increment * 1e9).rounded() / 1e9
        return steps.rounded() * increment
    }
}

// MARK: - Units

enum WeightUnit: String, CaseIterable, Identifiable {
    case kg, lb

    var id: String { rawValue }
    var label: String { rawValue.uppercased() }
    var defaultIncrement: Double { self == .kg ? 2.5 : 5.0 }
    var defaultBar: Double { self == .kg ? 20 : 45 }
}

enum WeightFormat {
    /// Only the decimals a weight needs: "100", "62.5", "1.25". Two decimals
    /// appear only when the value is exactly a multiple of 0.01 (a 1.25 kg plate,
    /// a 150.75 max); computed values like 147.8374 stay at one.
    static func string(_ value: Double) -> String {
        if value == value.rounded() { return String(format: "%.0f", value) }
        let hundredths = value * 100
        let isExactHundredth = abs(hundredths - hundredths.rounded()) < 1e-9
        let isExactTenth = abs(value * 10 - (value * 10).rounded()) < 1e-9
        return String(format: isExactHundredth && !isExactTenth ? "%.2f" : "%.1f", value)
    }
}
