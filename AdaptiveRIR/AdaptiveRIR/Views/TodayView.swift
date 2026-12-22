//
//  TodayView.swift
//  AdaptiveRIR
//
//  Home: the next session as a hero card, then a bento of the numbers that
//  matter this week.
//

import SwiftUI
import Charts

struct TodayView: View {
    @EnvironmentObject var store: AppStore
    @Binding var selectedTab: AppTab
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var showActiveWorkout = false
    @State private var showPlanBuilder = false
    @State private var builderPrefill: TrainingPlan?
    @State private var showSkipConfirm = false

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if let warning = store.storageWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.red)
                        .card()
                }

                if store.activeSession != nil {
                    liveSessionCard
                } else if let plan = store.activePlan, plan.isCompleted {
                    planCompleteCard(plan)
                } else if let plan = store.activePlan, let day = plan.suggestedDay(), let rx = store.prescription(for: day) {
                    nextWorkoutCard(plan: plan, day: day, rx: rx)
                } else {
                    noPlanCard
                }

                if let plan = store.activePlan {
                    tiles(plan)
                }

                if store.activeSession == nil {
                    freestyleRow
                }

                if let last = store.logs.first {
                    lastSessionRow(last)
                }
            }
            .screen()
            .tabBarInset()
            .navigationTitle("Today")
            .fullScreenCover(isPresented: $showActiveWorkout) {
                ActiveWorkoutScreen().environmentObject(store)
            }
            .sheet(isPresented: $showPlanBuilder) {
                PlanBuilderView(prefill: builderPrefill).environmentObject(store)
            }
        }
    }

    // MARK: - Hero cards

    private var liveSessionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(text: "In progress")
                Spacer()
                Pill(text: "\(store.activeSession?.log.totalCompletedSets ?? 0) sets done", color: Theme.green)
            }
            Text(store.activeSession?.log.title ?? "Live Session").font(.title.bold())
            Button { showActiveWorkout = true } label: { Label("Resume workout", systemImage: "play.fill") }
                .primaryButton()
        }
        .card()
    }

    private func nextWorkoutCard(plan: TrainingPlan, day: PlanDay, rx: WorkoutPrescription) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                SectionLabel(text: "Week \(plan.state.weekIndex) of \(plan.totalWeeks)")
                if rx.isDeload { Pill(text: "Deload", color: Theme.purple) }
                Spacer()
                Text("\(plan.daysRemainingThisWeek) left this week").font(.caption).foregroundStyle(.secondary)
            }
            Text(rx.title).font(.title.bold())
            if let weekday = day.weekday {
                Label(plan.isRestDay() ? "Rest day by your calendar · next up \(Weekday.long(weekday))" : "Scheduled for today",
                      systemImage: plan.isRestDay() ? "moon.zzz" : "calendar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(plan.isRestDay() ? Theme.purple : Theme.green)
            }

            VStack(spacing: 0) {
                ForEach(rx.exercises) { exercise in
                    HStack(spacing: 10) {
                        Circle().fill(exercise.role.color).frame(width: 7, height: 7)
                        Text(exercise.exerciseName).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(setSummary(exercise)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .padding(.vertical, 7)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spokenSummary(exercise))
                    if exercise.id != rx.exercises.last?.id { Divider() }
                }
            }

            Button {
                store.startWorkout(from: rx)
                showActiveWorkout = true
            } label: {
                Label(plan.isRestDay() ? "Train \(rx.title) anyway" : "Start \(rx.title)", systemImage: "bolt.fill")
            }
            .primaryButton()
            .accessibilityIdentifier("startWorkout")

            Button("Skip this day") { showSkipConfirm = true }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .confirmationDialog("Skip \(rx.title)?", isPresented: $showSkipConfirm, titleVisibility: .visible) {
                    Button("Skip — count it as done", role: .destructive) { store.skipDay(day) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Training maxes stay as they are. The week moves on without this session.")
                }
        }
        .card()
    }

    /// "Back Squat, 5 sets of 5 reps at 105 kg" for VoiceOver; the visible row says "5×5 @ 105".
    private func spokenSummary(_ exercise: ExercisePrescription) -> String {
        guard let first = exercise.sets.first else { return exercise.exerciseName }
        let reps = exercise.repRangeText.replacingOccurrences(of: "–", with: " to ")
        let weight = first.targetWeight > 0 ? " at \(WeightFormat.string(first.targetWeight)) \(unit.label)" : ""
        return "\(exercise.exerciseName), \(exercise.sets.count) \(exercise.sets.count == 1 ? "set" : "sets") of \(reps) reps\(weight)"
    }

    private func setSummary(_ exercise: ExercisePrescription) -> String {
        guard let first = exercise.sets.first else { return "" }
        let weight = first.targetWeight > 0 ? " @ \(WeightFormat.string(first.targetWeight))" : ""
        return "\(exercise.sets.count)×\(exercise.repRangeText)\(weight)"
    }

    private func planCompleteCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Cycle complete")
            Text("\(plan.name) is done").font(.title.bold())
            Text("All \(plan.totalWeeks) weeks are in the books. Build the next cycle with your new maxes.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                builderPrefill = plan
                showPlanBuilder = true
            } label: {
                Label("Start next cycle", systemImage: "arrow.clockwise")
            }
            .primaryButton()
        }
        .card()
    }

    private var noPlanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "No active plan")
            Text("Build your program").font(.title.bold())
            Text("Pick the lifts you train, enter your maxes, choose a split. The plan adjusts itself from your last-set RIR.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { showPlanBuilder = true } label: { Label("Create a plan", systemImage: "plus") }
                .primaryButton()
                .accessibilityIdentifier("createPlan")
        }
        .card()
    }

    // MARK: - Tiles

    /// Every tile opens Trends, where the full chart lives.
    private func tiles(_ plan: TrainingPlan) -> some View {
        // One tile per row at accessibility sizes: a half-width tile can't hold the numeral and its title.
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            Button { selectedTab = .trends } label: { maxTile(plan) }
                .accessibilityHint("Opens Trends")
            Button { selectedTab = .trends } label: { calibrationTile(plan) }
                .accessibilityHint("Opens Trends")
            Button { selectedTab = .plan } label: { weekTile(plan) }
                .accessibilityHint("Opens Plan")
            Button { selectedTab = .trends } label: { streakTile }
                .accessibilityHint("Opens Trends")
        }
        .buttonStyle(.plain)
    }

    /// Current max of the first core lift, with how it has moved this cycle.
    private func maxTile(_ plan: TrainingPlan) -> some View {
        let lift = plan.coreLifts.first ?? .squat
        let points = Metrics.trainingMaxSeries(exerciseID: lift.exerciseID, logs: store.logs)
        let current = plan.trainingMax(for: lift.exerciseID)
        let moved = points.first.map { current - $0.value }
        return StatTile(label: lift.title, value: WeightFormat.string(current), unit: unit.label, color: Theme.orange,
                        spokenLabel: lift.title + " training max",
                        detail: moved.map { abs($0) < 0.05 ? "Unchanged since your first session" : "\($0 > 0 ? "Up" : "Down") \(WeightFormat.string(abs($0))) \(unit.label) since your first session" } ?? "Moves after your first logged session") {
            Sparkline(values: points.map(\.value) + [current], color: Theme.orange)
        }
    }

    private func calibrationTile(_ plan: TrainingPlan) -> some View {
        let recent = Metrics.recentAdjustments(logs: store.logs, limit: 6)
        let up = recent.filter { $0 > 0 }.count
        return StatTile(label: "Last-set RIR", value: Metrics.calibrationWord(recent), color: Theme.purple, valueSize: 22,
                        detail: recent.isEmpty ? "No sessions yet" : "\(up) of \(recent.count) recent sessions above target") {
            VStack(alignment: .leading, spacing: 4) {
                SegmentedBar(filled: up, total: max(recent.count, 1), color: Theme.purple, height: 8)
                Text(recent.isEmpty ? "No sessions yet" : "\(up) of \(recent.count) above target")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func weekTile(_ plan: TrainingPlan) -> some View {
        let done = plan.state.completedDayIDsThisWeek.count
        return StatTile(label: "This week", value: "\(done)", unit: "of \(plan.days.count)", color: Theme.green,
                        spokenLabel: "Sessions this week",
                        detail: done >= plan.days.count ? "Week complete" : "\(plan.daysRemainingThisWeek) left") {
            SegmentedBar(filled: done, total: plan.days.count, color: Theme.green, height: 8)
        }
    }

    private var streakTile: some View {
        let streak = Metrics.weekStreak(logs: store.logs)
        return StatTile(label: "Streak", value: "\(streak)", unit: streak == 1 ? "week" : "weeks", color: Theme.green,
                        spokenLabel: "Training streak",
                        detail: streak == 0 ? "Train this week to start one" : "Consecutive weeks trained") {
            Text(streak == 0 ? "Train this week to start one" : "Consecutive weeks trained")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func lastSessionRow(_ log: WorkoutLog) -> some View {
        NavigationLink {
            WorkoutDetailView(log: log)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel(text: "Last session")
                    Text("\(log.title) · \(log.startedAt.formatted(.relative(presentation: .named)))")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                }
                Spacer()
                Text("\(log.totalCompletedSets) sets").font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }

    private var freestyleRow: some View {
        Button {
            store.startFreestyleWorkout()
            showActiveWorkout = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Freestyle session").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("Off-plan day? Log anything from the library.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "square.and.pencil").foregroundStyle(Theme.orange)
                    .accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sparkline

struct Sparkline: View {
    let values: [Double]
    var color: Color = Theme.orange

    var body: some View {
        if values.count >= 2 {
            Chart(Array(values.enumerated()), id: \.offset) { index, value in
                LineMark(x: .value("i", index), y: .value("v", value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                AreaMark(x: .value("i", index), y: .value("v", value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 36)
            .accessibilityHidden(true)
        } else {
            Text("Moves after your first logged session").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Shared metric helpers

enum Metrics {
    struct Point { let date: Date; let value: Double; let isDeload: Bool }

    /// Training max after each logged session of a lift, oldest first.
    static func trainingMaxSeries(exerciseID: String, logs: [WorkoutLog]) -> [Point] {
        logs.chronological.compactMap { log in
            guard let entry = log.entries.first(where: { $0.exerciseID == exerciseID && !$0.completedSets.isEmpty }),
                  let before = entry.trainingMax else { return nil }
            let adjustment = PlanEngine.adjustment(for: entry) ?? 0
            return Point(date: log.startedAt, value: before * (1 + adjustment), isDeload: log.isDeload ?? false)
        }
    }

    /// Training max the first logged session of a lift was loaded from: the
    /// baseline for "since start", before that session's own adjustment.
    static func trainingMaxStart(exerciseID: String, logs: [WorkoutLog]) -> Double? {
        logs.chronological.lazy.compactMap { log in
            log.entries.first { $0.exerciseID == exerciseID && !$0.completedSets.isEmpty }?.trainingMax
        }.first
    }

    /// Most recent training-max adjustments across all percent-based lifts, oldest first.
    static func recentAdjustments(logs: [WorkoutLog], limit: Int) -> [Double] {
        let all = logs.chronological.flatMap { log in
            log.entries.compactMap { PlanEngine.adjustment(for: $0) }
        }
        return Array(all.suffix(limit))
    }

    static func calibrationWord(_ recent: [Double]) -> String {
        guard recent.count >= 3 else { return "Settling in" }
        let up = recent.filter { $0 > 0 }.count
        let down = recent.filter { $0 < 0 }.count
        if down >= recent.count / 2 { return "Running hot" }
        if up >= recent.count * 3 / 4 { return "Climbing" }
        return "On target"
    }

    static func weekStart(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }

    /// Consecutive weeks (ending this week or last) with at least one session.
    static func weekStreak(logs: [WorkoutLog]) -> Int {
        let weeks = Set(logs.map { weekStart($0.startedAt) })
        var cursor = weekStart(Date())
        if !weeks.contains(cursor), let previous = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: cursor) {
            cursor = previous
        }
        var streak = 0
        while weeks.contains(cursor), let previous = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: cursor) {
            streak += 1
            cursor = previous
        }
        return streak
    }
}
