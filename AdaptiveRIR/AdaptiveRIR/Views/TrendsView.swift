//
//  TrendsView.swift
//  AdaptiveRIR
//
//  Per lift: training max over time (the engine's own prediction), rolling
//  best estimated 1RM, and how the last-set RIR has been moving the max.
//  Overall: consistency, weekly tonnage, weekly sets per muscle.
//

import SwiftUI
import Charts

struct TrendsView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    @State private var selectedLiftID = CoreLift.squat.exerciseID
    @State private var selectedMuscle: MuscleGroup = .chest
    @State private var detailExercise: ExerciseDefinition?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if store.logs.isEmpty {
                    EmptyCard(title: "Trends appear after you train", message: "Training max, estimated 1RM, consistency and volume show up once sessions are logged.")
                } else {
                    fourWeekCard
                    liftPicker
                    trainingMaxCard
                    repMaxCard
                    adjustmentsCard
                    e1rmCard
                    consistencyCard
                    tonnageCard
                    muscleVolumeCard
                }
            }
            .screen()
            .tabBarInset()
            .navigationTitle("Trends")
            .sheet(item: $detailExercise) { definition in
                ExerciseDetailView(definition: definition).environmentObject(store)
            }
            .onAppear {
                if !lifts.contains(where: { $0.id == selectedLiftID }), let first = lifts.first {
                    selectedLiftID = first.id
                }
            }
        }
    }

    // MARK: - Lift selection

    /// Core lifts of the active plan first, then any other logged compound.
    private var lifts: [ExerciseDefinition] {
        let logged = Set(store.logs.flatMap { $0.entries.map(\.exerciseID) })
        let core = (store.activePlan?.coreLifts ?? []).compactMap { ExerciseLibrary.find($0.exerciseID) }
        let others = ExerciseLibrary.all.filter { logged.contains($0.id) && $0.mechanic == .compound && !core.contains($0) }
        return core + others
    }

    /// Lift chips: the plan's core lifts first, then other logged compounds.
    private var liftPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(lifts) { lift in
                    let selected = lift.id == selectedLiftID
                    Button { withAnimation(reduceMotion ? nil : .snappy) { selectedLiftID = lift.id } } label: {
                        Text(lift.name)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(selected ? Theme.orange : Theme.card, in: Capsule())
                            .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
        }
    }

    /// Sessions of the selected lift, oldest first.
    private var sessions: [(log: WorkoutLog, entry: ExerciseEntryLog)] {
        store.logs
            .chronological
            .compactMap { log in
                log.entries.first { $0.exerciseID == selectedLiftID && !$0.completedSets.isEmpty }.map { (log, $0) }
            }
    }

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let value: Double
        var isDeload = false
    }

    // MARK: - Last four weeks

    private func window(_ weeksAgo: Int) -> [WorkoutLog] {
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: -28 * weeksAgo, to: now) ?? now
        let start = Calendar.current.date(byAdding: .day, value: -28, to: end) ?? end
        return store.logs.filter { $0.startedAt > start && $0.startedAt <= end }
    }

    private var fourWeekCard: some View {
        let current = window(0)
        let previous = window(1)
        let sessions = current.count
        let tonnage = current.reduce(0) { $0 + $1.totalVolume }
        let sets = current.reduce(0) { $0 + $1.totalCompletedSets }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Last 4 weeks")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { fourWeekStats(sessions, sets, tonnage, previous) }
                VStack(alignment: .leading, spacing: 8) { fourWeekStats(sessions, sets, tonnage, previous) }
            }
            if !previous.isEmpty {
                let previousTonnage = previous.reduce(0) { $0 + $1.totalVolume }
                let change = previousTonnage > 0 ? (tonnage - previousTonnage) / previousTonnage * 100 : 0
                Text(String(format: "Tonnage %@%.0f%% versus the four weeks before.", change >= 0 ? "+" : "", change))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    @ViewBuilder
    private func fourWeekStats(_ sessions: Int, _ sets: Int, _ tonnage: Double, _ previous: [WorkoutLog]) -> some View {
        windowStat("\(sessions)", "sessions", delta: sessions - previous.count)
        windowStat("\(sets)", "sets", delta: sets - previous.reduce(0) { $0 + $1.totalCompletedSets })
        windowStat(tonnageText(tonnage), "\(unit.label) lifted", delta: nil)
    }

    private func tonnageText(_ value: Double) -> String {
        value >= 10_000 ? String(format: "%.1fk", value / 1_000) : WeightFormat.string(value)
    }

    private func windowStat(_ value: String, _ label: String, delta: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.title3.bold()).monospacedDigit()
                if let delta, delta != 0 {
                    Text("\(delta > 0 ? "+" : "")\(delta)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(delta > 0 ? Theme.green : Theme.red)
                }
            }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
        .accessibilityValue(Self.deltaSpeech(delta))
    }

    private static func deltaSpeech(_ delta: Int?) -> String {
        guard let delta, delta != 0 else { return "" }
        return "\(delta > 0 ? "up" : "down") \(abs(delta)) on the four weeks before"
    }

    // MARK: - Rep maxes

    /// What the current training max implies for a true max effort at 1, 2,
    /// 3, 5 and 8 reps, via the same chart the e1RM estimate uses.
    private var repMaxCard: some View {
        let trainingMax = store.activePlan?.trainingMax(for: selectedLiftID) ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                metricHeader("What you could lift", Theme.orange)
                Spacer()
                if let definition = store.exercise(id: selectedLiftID) {
                    Button("Details") { detailExercise = definition }
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.orange)
                        .accessibilityLabel("Details for \(definition.name)")
                }
            }
            if trainingMax > 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 120 : 48), spacing: 8)], spacing: 8) {
                    ForEach([1, 2, 3, 5, 8], id: \.self) { reps in
                        let percent = E1RM.percentByRepsToFailure[reps] ?? 1
                        let load = WeightFormat.string(LoadRounding.round(trainingMax * percent, increment: unit.defaultIncrement))
                        VStack(spacing: 2) {
                            Text(load)
                                .font(.subheadline.weight(.bold)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.6)
                            Text("×\(reps)").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(load) \(unit.label) for \(reps) \(reps == 1 ? "rep" : "reps")")
                    }
                }
                Text("All-out sets from your training max and the RTS chart. The plan never asks for these — they're what the max means.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Shows once this lift is in your active plan.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: - Training max

    private var trainingMaxPoints: [Point] {
        sessions.compactMap { log, entry in
            guard let before = entry.trainingMax else { return nil }
            let adjustment = PlanEngine.adjustment(for: entry) ?? 0
            return Point(date: log.startedAt, value: before * (1 + adjustment), isDeload: log.isDeload ?? false)
        }
    }

    private var trainingMaxCard: some View {
        let points = trainingMaxPoints
        let current = store.activePlan?.trainingMax(for: selectedLiftID) ?? points.last?.value ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            metricHeader("Training max", Theme.orange)
            if current > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Numeral(value: WeightFormat.string(current), unit: unit.label, size: 34)
                    if let start = Metrics.trainingMaxStart(exerciseID: selectedLiftID, logs: store.logs), start > 0 {
                        deltaText(current - start, suffix: "since start")
                    }
                }
            }
            if points.count >= 2 {
                Chart(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Max", point.value))
                        .interpolationMethod(.stepEnd)
                        .foregroundStyle(Theme.orange)
                    PointMark(x: .value("Date", point.date), y: .value("Max", point.value))
                        .foregroundStyle(point.isDeload ? Theme.purple : Theme.orange)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 170)
                .accessibilityLabel("Training max over time for \(store.exercise(id: selectedLiftID)?.name ?? "this lift")")
                Text("The number every working weight is computed from. It moves only from the RIR you rate on your last set. Deload sessions are purple.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Log this lift in two sessions to see the max move.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: - Adjustments

    private struct AdjustmentPoint: Identifiable {
        let id = UUID()
        let date: Date
        let percent: Double
    }

    private var adjustmentPoints: [AdjustmentPoint] {
        sessions.suffix(12).compactMap { log, entry in
            guard let adjustment = PlanEngine.adjustment(for: entry) else { return nil }
            return AdjustmentPoint(date: log.startedAt, percent: adjustment * 100)
        }
    }

    private var calibrationSummary: String {
        let recent = adjustmentPoints.suffix(8).map(\.percent)
        guard recent.count >= 3 else { return "Log a few more sessions to see whether your maxes are calibrated." }
        let up = recent.filter { $0 > 0 }.count
        let down = recent.filter { $0 < 0 }.count
        if down >= recent.count / 2 { return "You're finishing under target more often than not — the max is running hot and is easing off." }
        if up >= recent.count * 3 / 4 { return "Plenty left in the tank most sessions — the max is climbing to catch up." }
        return "Mostly on target. The max is calibrated."
    }

    private var adjustmentsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            metricHeader("Last-set RIR · max adjustments", Theme.purple)
            let points = adjustmentPoints
            if points.isEmpty {
                Text("Adjustments appear after a percent-based session of this lift.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart(points) { point in
                    BarMark(x: .value("Session", point.date, unit: .day), y: .value("Change", point.percent))
                        .foregroundStyle(point.percent >= 0 ? Theme.purple : Theme.red)
                        .cornerRadius(3)
                    RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary.opacity(0.4))
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text("\(v >= 0 ? "+" : "")\(WeightFormat.string(v))%") }
                        }
                    }
                }
                .frame(height: 140)
                .accessibilityLabel("Training max change after each session, in percent")
                Text(calibrationSummary).font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: - Estimated 1RM

    /// Best estimate in the trailing six weeks at each session, so light weeks
    /// and deloads don't read as lost strength.
    private var e1rmPoints: [Point] {
        let raw: [Point] = sessions.compactMap { log, entry in
            guard !(log.isDeload ?? false), let best = entry.bestE1RM else { return nil }
            return Point(date: log.startedAt, value: best)
        }
        return raw.map { point in
            let window = raw.filter { $0.date <= point.date && $0.date >= point.date.addingTimeInterval(-42 * 86_400) }
            return Point(date: point.date, value: window.map(\.value).max() ?? point.value)
        }
    }

    private var e1rmCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            metricHeader("Estimated 1RM · best of last 6 weeks", Theme.orange)
            let points = e1rmPoints
            if points.count >= 2 {
                if let last = points.last {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Numeral(value: WeightFormat.string(last.value), unit: unit.label, size: 28)
                        if let first = points.first { deltaText(last.value - first.value, suffix: "since start") }
                    }
                }
                Chart(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("e1RM", point.value))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Theme.orange.opacity(0.7))
                    PointMark(x: .value("Date", point.date), y: .value("e1RM", point.value))
                        .foregroundStyle(Theme.orange.opacity(0.7))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 170)
                .accessibilityLabel("Estimated one-rep max over time")
                Text("From sets taken within 12 reps of failure (RTS chart). Lighter weeks are expected to read low, so the chart holds the recent best.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Needs two non-deload sessions with a set close enough to failure to estimate from.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: - Consistency

    private struct WeekValue: Identifiable {
        let id = UUID()
        let weekStart: Date
        let value: Double
    }

    private func weekStart(of date: Date) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }

    /// Last `weeks` calendar weeks, including empty ones, oldest first.
    private func weekly(weeks: Int = 8, _ valueOf: (WorkoutLog) -> Double) -> [WeekValue] {
        var byWeek: [Date: Double] = [:]
        for log in store.logs { byWeek[weekStart(of: log.startedAt), default: 0] += valueOf(log) }
        let thisWeek = weekStart(of: Date())
        return (0..<weeks).reversed().compactMap { offset in
            guard let start = Calendar.current.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) else { return nil }
            return WeekValue(weekStart: start, value: byWeek[start] ?? 0)
        }
    }

    private var consistencyCard: some View {
        let weeks = weekly { _ in 1 }
        let streak = Metrics.weekStreak(logs: store.logs)
        let planned = store.activePlan?.days.count
        return VStack(alignment: .leading, spacing: 10) {
            metricHeader("Consistency", Theme.green)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { consistencyStats(streak, weeks, planned) }
                VStack(alignment: .leading, spacing: 8) { consistencyStats(streak, weeks, planned) }
            }
            Chart(weeks) { week in
                BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Sessions", week.value))
                    .foregroundStyle(Theme.green)
                    .cornerRadius(3)
                if let planned {
                    RuleMark(y: .value("Planned", Double(planned)))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 120)
            .accessibilityLabel("Sessions per week for the last eight weeks")
        }
        .card()
    }

    @ViewBuilder
    private func consistencyStats(_ streak: Int, _ weeks: [WeekValue], _ planned: Int?) -> some View {
        stat("\(streak)", "week streak")
        stat("\(Int(weeks.suffix(4).map(\.value).reduce(0, +)))", "sessions · 4 wk")
        if let planned { stat("\(planned)", "planned / wk") }
    }

    // MARK: - Tonnage & muscle volume

    private var tonnageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            metricHeader("Weekly tonnage (\(unit.label))", Theme.orange)
            Chart(weekly { $0.totalVolume }) { week in
                BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Tonnage", week.value))
                    .foregroundStyle(Theme.orange.opacity(0.8))
                    .cornerRadius(3)
            }
            .frame(height: 120)
            .accessibilityLabel("Total weight lifted per week for the last eight weeks, in \(unit.label)")
        }
        .card()
    }

    private var muscleVolumeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            metricHeader("Weekly sets per muscle", Theme.green)
            Picker("Muscle", selection: $selectedMuscle) {
                ForEach(MuscleGroup.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.menu)
            let volumes = weekly { $0.effectiveSets(for: selectedMuscle, customs: store.customExercises) }
            if volumes.allSatisfy({ $0.value == 0 }) {
                Text("No sets logged for \(selectedMuscle.displayName) in the last 8 weeks.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart(volumes) { week in
                    BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("Sets", week.value))
                        .foregroundStyle(Theme.green.opacity(0.8))
                        .cornerRadius(3)
                }
                .frame(height: 120)
                .accessibilityLabel("Weekly sets for \(selectedMuscle.displayName)")
                Text("Direct work counts fully, secondary-muscle work counts half.").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .card()
    }

    // MARK: - Helpers

    private func deltaText(_ delta: Double, suffix: String) -> some View {
        Text("\(delta >= 0 ? "+" : "−")\(WeightFormat.string(abs(delta))) \(unit.label) \(suffix)")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(delta >= 0 ? Theme.green : Theme.red)
    }

    private func metricHeader(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            SectionLabel(text: text)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label)")
    }
}
