//
//  ExerciseDetailView.swift
//  AdaptiveRIR
//
//  What an exercise is (muscles, equipment, family) and what you've done
//  with it (best set, best estimated 1RM, recent sessions).
//

import SwiftUI
import Charts

struct ExerciseDetailView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    let definition: ExerciseDefinition

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    /// (date, entry) newest first.
    private var history: [(date: Date, entry: ExerciseEntryLog)] {
        store.logs.compactMap { log in
            log.entries.first { $0.exerciseID == definition.id && !$0.completedSets.isEmpty }.map { (log.startedAt, $0) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                aboutCard
                if history.isEmpty {
                    EmptyCard(title: "No sessions yet", message: "Your best set, estimated 1RM and recent sessions appear here once you log it.")
                } else {
                    bestsCard
                    recentCard
                }
            }
            .screen()
            .navigationTitle(definition.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    // MARK: - About

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Pill(text: definition.equipment.displayName, color: .secondary)
                Pill(text: definition.pattern.title, color: .secondary)
                Pill(text: definition.mechanic == .compound ? "Compound" : "Isolation", color: .secondary)
            }
            row("Primary", definition.primaryMuscles.map(\.displayName).joined(separator: ", "))
            if !definition.secondaryMuscles.isEmpty {
                row("Secondary", definition.secondaryMuscles.map(\.displayName).joined(separator: ", "))
            }
            row("Default reps", "\(definition.defaultRepLow)–\(definition.defaultRepHigh)")
            if let parent = CoreLift.parent(of: definition.id) {
                if parent.exerciseID == definition.id {
                    row("Role", "Core lift · runs on your 1RM and auto-regulates from the last set")
                } else {
                    row("Role", "Variation of \(parent.title) · starts at \(Int((CoreLift.ratio(for: definition.id) * 100).rounded()))% of its max, then auto-regulates on its own")
                }
            }
            if !definition.notes.isEmpty {
                Text(definition.notes).font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            Text(value).font(.subheadline)
        }
    }

    // MARK: - Bests

    private var bestsCard: some View {
        let sets = history.flatMap { $0.entry.completedSets }
        let heaviest = sets.max { ($0.weight, $0.reps) < ($1.weight, $1.reps) }
        let bestE1RM = history.compactMap { item in item.entry.bestE1RM.map { (date: item.date, value: $0) } }.max { $0.value < $1.value }
        return HStack(spacing: 12) {
            StatTile(label: "Heaviest set", value: WeightFormat.string(heaviest?.weight ?? 0), unit: unit.label, color: Theme.orange,
                     detail: heaviest.map { "\($0.reps) reps" }) {
                Text(heaviest.map { "× \($0.reps) reps" } ?? "—").font(.caption).foregroundStyle(.secondary)
            }
            StatTile(label: "Best e1RM", value: bestE1RM.map { WeightFormat.string($0.value) } ?? "—", unit: bestE1RM == nil ? nil : unit.label, color: Theme.purple,
                     detail: bestE1RM.map { $0.date.formatted(date: .abbreviated, time: .omitted) } ?? "Needs a set near failure") {
                Text(bestE1RM.map { $0.date.formatted(date: .abbreviated, time: .omitted) } ?? "Needs a set near failure")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Recent

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let weight: Double
    }

    private var recentCard: some View {
        let points = history.prefix(12).reversed().map { item in
            Point(date: item.date, weight: item.entry.completedSets.map(\.weight).max() ?? 0)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.orange).frame(width: 7, height: 7)
                SectionLabel(text: "Top set weight · last \(points.count) sessions")
            }
            if points.count >= 2 {
                Chart(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Theme.orange)
                    PointMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                        .foregroundStyle(Theme.orange)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 140)
            }
            ForEach(Array(history.prefix(5).enumerated()), id: \.offset) { _, item in
                HStack {
                    Text(item.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(summary(item.entry)).font(.caption.weight(.semibold)).monospacedDigit()
                }
                .padding(.vertical, 3)
            }
        }
        .card()
    }

    private func summary(_ entry: ExerciseEntryLog) -> String {
        let sets = entry.completedSets
        guard let weight = sets.map(\.weight).max() else { return "" }
        let reps = sets.filter { $0.weight >= weight * 0.95 }.map { String($0.reps) }.joined(separator: "/")
        return "\(WeightFormat.string(weight)) \(unit.label) × \(reps)"
    }
}

extension MovementPattern {
    var title: String {
        switch self {
        case .horizontalPush: return "Horizontal push"
        case .inclinePush: return "Incline push"
        case .verticalPush: return "Vertical push"
        case .horizontalPull: return "Horizontal pull"
        case .verticalPull: return "Vertical pull"
        case .squat: return "Squat"
        case .hinge: return "Hinge"
        case .lunge: return "Lunge"
        case .isolation: return "Isolation"
        case .core: return "Core"
        case .carry: return "Carry"
        }
    }
}
