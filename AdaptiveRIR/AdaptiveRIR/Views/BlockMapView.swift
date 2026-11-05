//
//  BlockMapView.swift
//  AdaptiveRIR
//
//  The whole 21-week cycle as a table: intensity, reps and last-set RIR for
//  core lifts and variations, with the current week highlighted.
//

import SwiftUI

struct BlockMapView: View {
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Each block climbs for six weeks and ends on a deload. Loads are these percentages of your training max at the time, so they rise as the max does.")
                .font(.subheadline).foregroundStyle(.secondary)

            VStack(spacing: 0) {
                headerRow
                ForEach(1...max(1, plan.totalWeeks), id: \.self) { week in
                    row(week)
                    if plan.isDeload(week: week) && week < plan.totalWeeks {
                        Divider().padding(.vertical, 4)
                    }
                }
            }
            .card()
        }
        .screen()
        .tabBarInset()
        .navigationTitle("Block map")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headerRow: some View {
        HStack {
            Text("Week").frame(width: 48, alignment: .leading)
            Text("Core lifts").frame(maxWidth: .infinity, alignment: .leading)
            Text("Variations").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.bottom, 6)
    }

    private func row(_ week: Int) -> some View {
        let main = PlanEngine.weekRx(role: .main, week: week)
        let aux = PlanEngine.weekRx(role: .auxiliary, week: week)
        let isCurrent = week == plan.state.weekIndex
        let isDeload = plan.isDeload(week: week)
        let isPast = week < plan.state.weekIndex
        return HStack {
            HStack(spacing: 4) {
                Text("\(week)").font(.subheadline.weight(.bold)).monospacedDigit()
                if isDeload { Circle().fill(Theme.purple).frame(width: 5, height: 5) }
            }
            .frame(width: 48, alignment: .leading)
            cell(main)
            cell(aux)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isCurrent ? Theme.orange.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .opacity(isPast ? 0.55 : 1)
        .accessibilityElement(children: .combine)
    }

    private func cell(_ rx: PlanEngine.WeekRx) -> some View {
        HStack(spacing: 6) {
            Text("\(Int((rx.intensity * 100).rounded()))%").font(.subheadline.weight(.semibold)).monospacedDigit()
            Text("\(rx.sets)×\(rx.reps)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Text("RIR \(rx.rir)").font(.caption).foregroundStyle(Theme.purple).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
