//
//  HistoryView.swift
//  AdaptiveRIR
//
//  Logged workouts with detail drill-down.
//

import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }
    @State private var lastDeleted: WorkoutLog?

    var body: some View {
        Group {
            if store.logs.isEmpty {
                VStack {
                    EmptyCard(title: "No workouts yet", message: "Finish a session from Today and it lands here.")
                    Spacer()
                }
                .screen()
            } else {
                List {
                    ForEach(store.logs) { log in
                        NavigationLink { WorkoutDetailView(log: log) } label: { row(log) }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.compactMap { store.logs.indices.contains($0) ? store.logs[$0] : nil }
                        for log in doomed { store.deleteLog(log) }
                        lastDeleted = doomed.last
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .tabBarInset()
        .navigationTitle("History")
        .overlay(alignment: .bottom) {
            if let deleted = lastDeleted {
                HStack {
                    Text("Deleted \(deleted.title)").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Undo") {
                        store.restoreLog(deleted)
                        lastDeleted = nil
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.orange)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .padding(.horizontal, 20)
                .padding(.bottom, Theme.tabBarInset)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: deleted.id) {
                    try? await Task.sleep(for: .seconds(6))
                    if lastDeleted?.id == deleted.id { lastDeleted = nil }
                }
            }
        }
        .animation(.snappy, value: lastDeleted?.id)
    }

    private func row(_ log: WorkoutLog) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(log.title).font(.subheadline.weight(.semibold))
                if let week = log.weekIndex, week > 0 { Pill(text: "W\(week)", color: Theme.purple) }
            }
            Text("\(log.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(log.totalCompletedSets) sets · \(WeightFormat.string(log.totalVolume)) \(unit.label)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Detail

struct WorkoutDetailView: View {
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue
    let log: WorkoutLog

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            summaryCard
            ForEach(log.entries) { entry in entryCard(entry) }
            if !log.notes.isEmpty {
                Text(log.notes).font(.subheadline).foregroundStyle(.secondary).card()
            }
        }
        .screen()
        .tabBarInset()
        .navigationTitle(log.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summaryCard: some View {
        HStack(spacing: 12) {
            stat("Sets", "\(log.totalCompletedSets)")
            stat("Volume", "\(WeightFormat.string(log.totalVolume)) \(unit.label)")
            if let ended = log.endedAt {
                stat("Duration", "\(max(1, Int(ended.timeIntervalSince(log.startedAt) / 60))) min")
            }
            if let heartRate = log.averageHeartRate {
                stat("Avg HR", "\(Int(heartRate.rounded()))")
            }
        }
        .card()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline)
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func entryCard(_ entry: ExerciseEntryLog) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.exerciseName).font(.subheadline.weight(.semibold))
                Spacer()
                if let adjustment = PlanEngine.adjustment(for: entry), log.planID != nil {
                    Pill(text: String(format: "max %@%.1f%%", adjustment >= 0 ? "+" : "", adjustment * 100),
                         color: adjustment > 0 ? Theme.green : (adjustment < 0 ? Theme.red : Theme.purple))
                }
                if let e1rm = entry.bestE1RM {
                    Text("e1RM \(WeightFormat.string(e1rm))").font(.caption.weight(.semibold)).foregroundStyle(Theme.orange)
                }
            }
            // RIR is rated once per exercise, on the last set, so only that row shows it.
            let lastSetID = entry.completedSets.last?.id
            ForEach(entry.completedSets) { set in
                HStack {
                    Text("Set \(set.setNumber)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(WeightFormat.string(set.weight)) \(unit.label) × \(set.reps)" + (set.id == lastSetID ? " @ RIR \(set.rir)" : ""))
                        .font(.caption.weight(.semibold)).monospacedDigit()
                }
            }
            if !entry.notes.isEmpty {
                Text(entry.notes).font(.caption.italic()).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}
