//
//  GymMath.swift
//  AdaptiveRIR
//
//  Small pure helpers for the gym floor: warm-up ramps, plate loading, and
//  the post-session summary.
//

import Foundation

// MARK: - Warm-ups

enum WarmUp {
    struct Step: Hashable, Identifiable {
        let weight: Double
        let reps: Int
        var id: Double { weight }
    }

    /// Empty bar, then ~50 / 70 / 85 % of the working weight. Steps that
    /// would land on or above the working weight are dropped.
    static func steps(workingWeight: Double, bar: Double, increment: Double) -> [Step] {
        guard workingWeight > bar, bar > 0 else { return [] }
        var steps = [Step(weight: bar, reps: 8)]
        for (fraction, reps) in [(0.5, 5), (0.7, 3), (0.85, 1)] {
            let weight = LoadRounding.round(workingWeight * fraction, increment: increment)
            guard weight > (steps.last?.weight ?? 0), weight < workingWeight else { continue }
            steps.append(Step(weight: weight, reps: reps))
        }
        return steps
    }
}

// MARK: - Plates

enum Plates {
    /// A typical commercial gym: 20 kg / 45 lb is the biggest plate.
    static func available(for unit: WeightUnit) -> [Double] {
        unit == .kg ? [20, 15, 10, 5, 2.5, 1.25] : [45, 35, 25, 10, 5, 2.5]
    }

    /// Plates to load on each side, heaviest first; nil when the weight can't
    /// be made from the given plates.
    static func perSide(total: Double, bar: Double, plates: [Double]) -> [Double]? {
        guard total >= bar, bar > 0 else { return nil }
        var remaining = (total - bar) / 2
        var result: [Double] = []
        for plate in plates.sorted(by: >) {
            while remaining + 0.001 >= plate {
                result.append(plate)
                remaining -= plate
            }
        }
        return remaining < 0.01 ? result : nil
    }

    static func text(_ plates: [Double]) -> String {
        plates.isEmpty ? "empty bar" : plates.map(WeightFormat.string).joined(separator: " · ")
    }
}

// MARK: - Session summary

struct SessionSummary: Identifiable {
    struct MaxChange: Identifiable {
        let id: String        // exerciseID
        let name: String
        let before: Double
        let after: Double
        var percent: Double { before > 0 ? (after - before) / before * 100 : 0 }
    }

    struct Record: Identifiable {
        let id: String        // exerciseID
        let name: String
        let e1RM: Double
        let previousBest: Double
    }

    let id = UUID()
    let log: WorkoutLog
    let maxChanges: [MaxChange]
    let records: [Record]
    /// Set when this session closed out a week of the plan.
    var weekCompleted: Int? = nil
    var nextWeekIsDeload = false

    var durationMinutes: Int {
        guard let ended = log.endedAt else { return 0 }
        return max(1, Int(ended.timeIntervalSince(log.startedAt) / 60))
    }

    /// Compare the plan before and after the session, and the session's
    /// e1RMs against everything logged before it.
    static func build(log: WorkoutLog, before: TrainingPlan?, after: TrainingPlan?, previousLogs: [WorkoutLog]) -> SessionSummary {
        var changes: [MaxChange] = []
        if let before, let after {
            var seen = Set<String>()
            for entry in log.entries where entry.role != .accessory && seen.insert(entry.exerciseID).inserted {
                let old = before.trainingMax(for: entry.exerciseID)
                let new = after.trainingMax(for: entry.exerciseID)
                guard old > 0, abs(new - old) > 0.001 else { continue }
                changes.append(MaxChange(id: entry.exerciseID, name: entry.exerciseName, before: old, after: new))
            }
        }

        var records: [Record] = []
        var seen = Set<String>()
        for entry in log.entries where seen.insert(entry.exerciseID).inserted {
            guard let best = entry.bestE1RM else { continue }
            let previous = previousLogs
                .flatMap(\.entries)
                .filter { $0.exerciseID == entry.exerciseID }
                .compactMap(\.bestE1RM)
                .max()
            if let previous, best > previous + 0.01 {
                records.append(Record(id: entry.exerciseID, name: entry.exerciseName, e1RM: best, previousBest: previous))
            }
        }

        var summary = SessionSummary(log: log, maxChanges: changes, records: records)
        if let before, let after, after.state.weekIndex > before.state.weekIndex {
            summary.weekCompleted = before.state.weekIndex
            summary.nextWeekIsDeload = after.isDeloadWeek && !after.isCompleted
        }
        return summary
    }
}

// MARK: - Unit conversion

enum UnitConversion {
    static let kgPerLb = 0.45359237

    static func convert(_ value: Double, from: WeightUnit, to: WeightUnit) -> Double {
        guard from != to else { return value }
        return from == .kg ? value / kgPerLb : value * kgPerLb
    }

    /// A stored training max in another unit, kept to hundredths. Rounding
    /// maxes to the nearest half unit moved them by up to 0.36 kg per round
    /// trip, enough to tip a prescribed load over a plate step.
    static func convertMax(_ value: Double, from: WeightUnit, to: WeightUnit) -> Double {
        (convert(value, from: from, to: to) * 100).rounded() / 100
    }
}

// MARK: - CSV export

enum WorkoutExport {
    /// One row per set, newest session first.
    static func csv(logs: [WorkoutLog], unit: WeightUnit) -> String {
        let formatter = ISO8601DateFormatter()
        var lines = ["date,workout,week,exercise,role,set,weight_\(unit.rawValue),reps,rir,completed,notes"]
        for log in logs {
            for entry in log.entries {
                for set in entry.sets {
                    let fields: [String] = [
                        formatter.string(from: log.startedAt),
                        quote(log.title), log.weekIndex.map(String.init) ?? "",
                        quote(entry.exerciseName), entry.role.rawValue,
                        String(set.setNumber), WeightFormat.string(set.weight), String(set.reps), String(set.rir),
                        set.isCompleted ? "1" : "0", quote(entry.notes),
                    ]
                    lines.append(fields.joined(separator: ","))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    static func writeTemporaryFile(logs: [WorkoutLog], unit: WeightUnit) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("adaptive-rir-workouts.csv")
        do {
            try csv(logs: logs, unit: unit).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private static func quote(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

// MARK: - Log ordering

extension Array where Element == WorkoutLog {
    /// Oldest first. AppStore keeps logs newest-first, so this is normally a
    /// cheap reversal; anything else is sorted.
    var chronological: [WorkoutLog] {
        var newestFirst = true
        for i in indices.dropFirst() where self[i - 1].startedAt < self[i].startedAt {
            newestFirst = false
            break
        }
        return newestFirst ? reversed() : sorted { $0.startedAt < $1.startedAt }
    }

    /// Newest first.
    var newestFirst: [WorkoutLog] { chronological.reversed() }
}
