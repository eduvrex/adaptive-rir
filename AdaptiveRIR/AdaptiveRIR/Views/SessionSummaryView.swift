//
//  SessionSummaryView.swift
//  AdaptiveRIR
//
//  Shown once after Finish: what the session did to the training maxes,
//  any new estimated-1RM bests, and the session totals.
//

import SwiftUI

struct SessionSummaryView: View {
    let summary: SessionSummary
    let onDone: () -> Void
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                header
                totals
                if let week = summary.weekCompleted { weekCard(week) }
                heartRateCard
                if !summary.maxChanges.isEmpty { maxChangesCard }
                if !summary.records.isEmpty { recordsCard }
                if summary.maxChanges.isEmpty && summary.records.isEmpty {
                    Text(summary.log.planID == nil
                         ? "Freestyle sessions don't move training maxes. They still count toward volume and estimated 1RMs."
                         : "Every max held steady this session: you finished on target.")
                        .font(.subheadline).foregroundStyle(.secondary).card()
                }
                Button(action: onDone) { Label("Done", systemImage: "checkmark") }
                    .primaryButton()
                    .accessibilityIdentifier("summaryDone")
            }
            .screen()
            .navigationTitle("Session complete")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: summary.log.startedAt.formatted(date: .abbreviated, time: .shortened))
            Text(summary.log.title).font(.title.bold())
        }
    }

    private var totals: some View {
        HStack(spacing: 12) {
            stat("\(summary.durationMinutes)", "min", Theme.green)
            stat("\(summary.log.totalCompletedSets)", "sets", Theme.purple)
            stat(WeightFormat.string(summary.log.totalVolume), unit.label, Theme.orange)
        }
    }

    @ViewBuilder
    private var heartRateCard: some View {
        if let average = summary.log.averageHeartRate {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").font(.title2).foregroundStyle(Theme.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(average.rounded())) bpm average").font(.headline)
                    Text(summary.log.maxHeartRate.map { "Peak \(Int($0.rounded())) bpm · saved to Apple Health" } ?? "Saved to Apple Health")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .card()
        }
    }

    private func stat(_ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Numeral(value: value, unit: unit, size: 26)
        }
        .card()
    }

    private func weekCard(_ week: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "flag.checkered").font(.title2).foregroundStyle(Theme.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("Week \(week) complete").font(.headline)
                Text(summary.nextWeekIsDeload
                     ? "Next up is a deload week: lighter loads, same lifts."
                     : "Week \(week + 1) starts with your next session.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var maxChangesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.purple).frame(width: 7, height: 7)
                SectionLabel(text: "Training maxes")
            }
            ForEach(summary.maxChanges) { change in
                HStack {
                    Text(change.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(WeightFormat.string(change.before)) → \(WeightFormat.string(change.after))")
                        .font(.subheadline).monospacedDigit()
                    Text(String(format: "%@%.1f%%", change.percent >= 0 ? "+" : "", change.percent))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(change.percent >= 0 ? Theme.green : Theme.red)
                        .frame(width: 52, alignment: .trailing)
                }
                .padding(.vertical, 4)
            }
            Text("Set by the RIR you rated on your last set. Next week's loads are computed from the new numbers.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private var recordsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(Theme.orange).frame(width: 7, height: 7)
                SectionLabel(text: "New bests · estimated 1RM")
            }
            ForEach(summary.records) { record in
                HStack {
                    Text(record.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(WeightFormat.string(record.e1RM)) \(unit.label)").font(.subheadline.weight(.bold)).monospacedDigit()
                    Text("was \(WeightFormat.string(record.previousBest))").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
        .card()
    }
}
