//
//  ActiveWorkoutScreen.swift
//  AdaptiveRIR
//
//  Live logging: pinned session strip (time, sets, rest timer), up-next
//  strip, editable set rows, RIR chips on the last set only.
//

import SwiftUI

struct ActiveWorkoutScreen: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var health: HealthManager
    @AppStorage("healthSync") private var healthSync = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue
    @AppStorage("restSeconds") private var restSeconds = 120

    @AppStorage("barWeight") private var barWeight = 0.0
    @AppStorage("restAlerts") private var restAlerts = true

    @State private var showDiscardConfirm = false
    @State private var showFinishConfirm = false
    @State private var showExercisePicker = false
    @State private var swappingEntryID: UUID?
    @State private var detailExercise: ExerciseDefinition?
    @State private var summary: SessionSummary?
    @State private var restEndsAt: Date?

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    private var sessionBinding: Binding<ActiveSession>? {
        guard let snapshot = store.activeSession else { return nil }
        // Fall back to the snapshot: SwiftUI can re-read this binding after
        // finishActiveSession() clears the session but before the view tears down.
        return Binding(
            get: { store.activeSession ?? snapshot },
            set: { store.updateActiveSession($0) }
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if let binding = sessionBinding {
                    sessionBody(binding)
                } else {
                    Text("No active session").foregroundStyle(.secondary)
                }
            }
            .navigationTitle(store.activeSession?.log.title ?? "Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { showDiscardConfirm = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Discard workout")
                }
                ToolbarItem(placement: .keyboard) {
                    HStack {
                        Spacer()
                        Button("Done") { Keyboard.dismiss() }
                    }
                }
            }
            .confirmationDialog("Discard this workout?", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
                Button("Discard workout", role: .destructive) {
                    RestNotifier.shared.cancel()
                    if let log = store.activeSession?.log { health.endSession(save: false, title: log.title, startedAt: log.startedAt) }
                    store.discardActiveSession()
                    dismiss()
                }
                Button("Keep going", role: .cancel) {}
            }
            .confirmationDialog(
                finishConfirmTitle, isPresented: $showFinishConfirm, titleVisibility: .visible
            ) {
                Button("Finish anyway") { finishWorkout() }
                Button("Keep going", role: .cancel) {}
            } message: {
                Text("Sets you haven't ticked won't be logged.")
            }
            .sheet(isPresented: $showExercisePicker) {
                ExercisePickerView { definition in
                    store.addExerciseToActiveSession(definition)
                }
                .environmentObject(store)
            }
            .sheet(isPresented: Binding(get: { swappingEntryID != nil }, set: { if !$0 { swappingEntryID = nil } })) {
                ExercisePickerView { definition in
                    if let id = swappingEntryID { store.swapExerciseInActiveSession(entryID: id, with: definition) }
                    swappingEntryID = nil
                }
                .environmentObject(store)
            }
            .sheet(item: $detailExercise) { definition in
                ExerciseDetailView(definition: definition).environmentObject(store)
            }
            .sheet(item: $summary, onDismiss: { dismiss() }) { summary in
                SessionSummaryView(summary: summary) { self.summary = nil }
                    .interactiveDismissDisabled()
            }
        }
    }

    private var bar: Double { barWeight > 0 ? barWeight : unit.defaultBar }

    private var finishConfirmTitle: String {
        let open = store.activeSession.map { Self.openSets(in: $0.log) } ?? 0
        return open == 1 ? "1 set isn't ticked yet. Finish the workout?" : "\(open) sets aren't ticked yet. Finish the workout?"
    }

    /// "Last time: 60 kg × 10 · 10 · 9" for accessories with history.
    private func lastTimeText(for entry: ExerciseEntryLog, planID: UUID?) -> String? {
        guard entry.role == .accessory,
              let last = DoubleProgression.lastEntry(exerciseID: entry.exerciseID, planID: planID, logs: store.logs) else { return nil }
        let sets = last.completedSets
        guard let weight = sets.map(\.weight).max() else { return nil }
        let reps = sets.filter { $0.weight >= weight * 0.95 }.map { String($0.reps) }.joined(separator: " · ")
        if weight <= 0 {
            // Pull-ups, dips and the like are logged at 0; anything else at 0 means no weight was entered.
            return store.exercise(id: entry.exerciseID)?.equipment == .bodyweight ? "Last time: bodyweight × \(reps)" : nil
        }
        return "Last time: \(WeightFormat.string(weight)) \(unit.label) × \(reps)"
    }

    /// The note the lifter left on this exercise last time, so "notes for
    /// next time" actually reach next time.
    private func lastNote(for entry: ExerciseEntryLog) -> String? {
        let note = store.logs
            .newestFirst
            .lazy
            .filter { $0.id != entry.id }
            .compactMap { log in log.entries.first { $0.exerciseID == entry.exerciseID && !$0.notes.isEmpty }?.notes }
            .first
        return note
    }

    private func sessionBody(_ session: Binding<ActiveSession>) -> some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 14) {
                upNextStrip(session.wrappedValue.log) { id in
                    withAnimation { proxy.scrollTo(id, anchor: .top) }
                }

                ForEach(session.log.entries) { $entry in
                    ExerciseLogCard(
                        entry: $entry,
                        guidance: session.wrappedValue.guidance[entry.id],
                        repRange: session.wrappedValue.repRanges[entry.id],
                        lastTime: lastTimeText(for: entry, planID: session.wrappedValue.log.planID),
                        lastNote: lastNote(for: entry),
                        unit: unit,
                        bar: bar,
                        onSetCompleted: { startRest(for: entry.exerciseName) },
                        rirRated: session.wrappedValue.isRated(entry.id),
                        onRated: { session.wrappedValue.ratedEntryIDs = (session.wrappedValue.ratedEntryIDs ?? []).union([entry.id]) },
                        canSwap: entry.role == .accessory,
                        onShowDetail: { detailExercise = store.exercise(id: entry.exerciseID) },
                        onSwap: { swappingEntryID = entry.id },
                        onRemove: { store.removeExerciseFromActiveSession(entryID: entry.id) }
                    )
                    .id(entry.id)
                }

                Button { showExercisePicker = true } label: { Label("Add exercise", systemImage: "plus") }
                    .secondaryButton()

                Button {
                    // Finishing can't be undone, and the button sits right
                    // under the last exercise: confirm when sets are still open.
                    if Self.openSets(in: session.wrappedValue.log) > 0 {
                        showFinishConfirm = true
                    } else {
                        finishWorkout()
                    }
                } label: {
                    Label("Finish workout", systemImage: "checkmark")
                }
                .primaryButton()
                .disabled(session.wrappedValue.log.totalCompletedSets == 0)
                .accessibilityHint(session.wrappedValue.log.totalCompletedSets == 0 ? "Complete at least one set first" : "")
                .accessibilityIdentifier("finishWorkout")
            }
            .screen()
            .safeAreaInset(edge: .top, spacing: 0) {
                SessionStrip(log: session.wrappedValue.log, restEndsAt: restEndsAt, heartRate: health.currentHeartRate) { endRest() }
            }
            .onAppear {
                if healthSync, !health.isSessionRunning { health.startSession() }
            }
            .onDisappear { RestNotifier.shared.cancel() }
        }
    }

    static func openSets(in log: WorkoutLog) -> Int {
        log.entries.reduce(0) { $0 + $1.sets.count - $1.completedSets.count }
    }

    private func finishWorkout() {
        RestNotifier.shared.cancel()
        if healthSync, var live = store.activeSession {
            live.log.averageHeartRate = health.averageHeartRate
            live.log.maxHeartRate = health.maxHeartRate
            store.updateActiveSession(live)
            health.endSession(save: true, title: live.log.title, startedAt: live.log.startedAt)
            health.resetReadings()
        }
        if let result = store.finishActiveSession() {
            summary = result
        } else {
            dismiss()
        }
    }

    private func startRest(for exercise: String) {
        let endsAt = Date().addingTimeInterval(TimeInterval(restSeconds))
        restEndsAt = endsAt
        if restAlerts {
            RestNotifier.shared.schedule(endingAt: endsAt, exercise: exercise)
        }
    }

    private func endRest() {
        restEndsAt = nil
        RestNotifier.shared.cancel()
    }

    private func upNextStrip(_ log: WorkoutLog, jump: @escaping (UUID) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(log.entries) { entry in
                    let done = entry.completedSets.count
                    let total = entry.sets.count
                    Button { jump(entry.id) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(done >= total ? Theme.green : entry.role.color).frame(width: 6, height: 6)
                            Text(entry.exerciseName).font(.caption.weight(.semibold)).lineLimit(1)
                            Text("\(done)/\(total)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(entry.exerciseName), \(done) of \(total) sets done")
                    .accessibilityHint("Scrolls to this exercise")
                }
            }
        }
    }
}

// MARK: - Session strip

private struct SessionStrip: View {
    let log: WorkoutLog
    let restEndsAt: Date?
    var heartRate: Double? = nil
    let onSkipRest: () -> Void

    private var totalSets: Int { log.entries.reduce(0) { $0 + $1.sets.count } }
    /// How long "Rest done" stays up before the pill removes itself.
    private static let restDoneLinger: TimeInterval = 8

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 14) {
                stat("timer", elapsed(context.date), .secondary)
                    .accessibilityLabel("Elapsed time \(elapsed(context.date))")
                    .accessibilityAddTraits(.updatesFrequently)
                stat("checkmark.circle", "\(log.totalCompletedSets)/\(totalSets)", Theme.green)
                    .accessibilityLabel("\(log.totalCompletedSets) of \(totalSets) sets done")
                if let heartRate {
                    stat("heart.fill", "\(Int(heartRate.rounded()))", Theme.red)
                        .accessibilityLabel("Heart rate \(Int(heartRate.rounded())) beats per minute")
                }
                Spacer()
                // Rest timer: counts down after each set, says so, and clears
                // itself shortly after it ends. Tapping skips the rest.
                if let restEndsAt, context.date.timeIntervalSince(restEndsAt) < Self.restDoneLinger {
                    let remaining = max(0, Int(restEndsAt.timeIntervalSince(context.date).rounded()))
                    Button(action: onSkipRest) {
                        HStack(spacing: 6) {
                            if remaining == 0 {
                                Image(systemName: "checkmark")
                                Text("Rest done")
                            } else {
                                Text("Rest")
                                Text(String(format: "%d:%02d", remaining / 60, remaining % 60)).monospacedDigit()
                                Text("· Skip").fontWeight(.semibold).opacity(0.85)
                            }
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(remaining == 0 ? Theme.green : Theme.orange, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("restTimer")
                    .accessibilityLabel(remaining == 0 ? "Rest done" : "Rest, \(remaining / 60) minutes \(remaining % 60) seconds left")
                    .accessibilityHint(remaining == 0 ? "Dismisses the timer" : "Skips the rest")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private func elapsed(_ now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(log.startedAt)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func stat(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .accessibilityElement(children: .ignore)   // read as one item; every caller supplies the label
    }
}

// MARK: - Exercise Card

private struct ExerciseLogCard: View {
    @Binding var entry: ExerciseEntryLog
    let guidance: String?
    let repRange: String?
    let lastTime: String?
    let lastNote: String?
    let unit: WeightUnit
    let bar: Double
    let onSetCompleted: () -> Void
    /// The lifter tapped a RIR chip. Percent-based lifts stay open until then,
    /// because that rating is what moves the training max.
    let rirRated: Bool
    let onRated: () -> Void
    let canSwap: Bool
    let onShowDetail: () -> Void
    let onSwap: () -> Void
    let onRemove: () -> Void

    @State private var showWarmUp = false
    @State private var expandedWhenDone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    // Same scaling as the set rows, so the column titles stay over their fields.
    @ScaledMetric(relativeTo: .subheadline) private var weightWidth: CGFloat = 72
    @ScaledMetric(relativeTo: .subheadline) private var repsWidth: CGFloat = 56

    private var isBarbell: Bool { ExerciseLibrary.find(entry.exerciseID)?.equipment == .barbell }
    private var workingWeight: Double { entry.sets.first?.weight ?? 0 }
    private var isDone: Bool { !entry.sets.isEmpty && entry.completedSets.count == entry.sets.count }
    private var needsRating: Bool { entry.role != .accessory && !rirRated }

    var body: some View {
        Group {
            if isDone && !needsRating && !expandedWhenDone {
                collapsed
            } else {
                expanded
            }
        }
        .onChange(of: isDone) { _, done in if !done { expandedWhenDone = false } }
    }

    /// Finished exercises fold to one line so the next one is in reach.
    private var collapsed: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { expandedWhenDone = true }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.exerciseName).font(.headline).foregroundStyle(.primary)
                    Text(doneSummary).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the sets again")
    }

    private var doneSummary: String {
        let sets = entry.completedSets
        let weight = sets.map(\.weight).max() ?? 0
        let reps = sets.map { String($0.reps) }.joined(separator: " · ")
        let rir = entry.role == .accessory ? "" : " · last set RIR \(sets.last?.rir ?? 0)"
        return "\(sets.count) sets · \(WeightFormat.string(weight)) \(unit.label) × \(reps)\(rir)"
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 12) {
            // At accessibility sizes the pill and menu drop below the name so it can't break mid-word.
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    titleButton
                    HStack { rolePill; Spacer(); optionsMenu }
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    titleButton
                    Spacer()
                    rolePill
                    optionsMenu
                }
            }

            if let guidance, !guidance.isEmpty {
                Text(guidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 12))
            }

            if let lastTime {
                Label(lastTime, systemImage: "clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            if let lastNote {
                Label(lastNote, systemImage: "note.text")
                    .font(.caption).foregroundStyle(Theme.orange)
            }

            if isBarbell, workingWeight > bar {
                barHelper
            }

            if !typeSize.isAccessibilitySize {
                HStack(spacing: 8) {
                    Text("Set").frame(width: 28, alignment: .leading)
                    Text(unit.label).frame(width: weightWidth)
                    Text("Reps").frame(width: repsWidth)
                    Spacer()
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)   // every field carries its own label
            }

            VStack(spacing: 6) {
                ForEach($entry.sets) { $set in
                    SetRow(set: $set, onCompleted: onSetCompleted)
                }
            }

            if let lastIndex = entry.sets.indices.last {
                rirChips(for: $entry.sets[lastIndex])
            }

            HStack {
                Button {
                    var newSet = entry.sets.last ?? SetLog(setNumber: 0)
                    newSet.id = UUID()
                    newSet.setNumber = (entry.sets.last?.setNumber ?? 0) + 1
                    newSet.isCompleted = false
                    entry.sets.append(newSet)
                } label: {
                    Label("Add set", systemImage: "plus")
                }
                if entry.sets.count > 1 {
                    Button(role: .destructive) { entry.sets.removeLast() } label: { Label("Remove set", systemImage: "minus") }
                }
                Spacer()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderless)

            TextField("Notes for next time", text: $entry.notes, axis: .vertical)
                .font(.caption)
                .lineLimit(1...3)
                .padding(8)
                .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10))
        }
        .card()
    }

    private var titleButton: some View {
        Button(action: onShowDetail) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.exerciseName).font(.headline).foregroundStyle(.primary)
                    Image(systemName: "info.circle").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows muscles, equipment and your history")
    }

    private var rolePill: some View { Pill(text: entry.role.label, color: entry.role.color) }

    private var optionsMenu: some View {
        Menu {
            if isDone { Button { withAnimation(reduceMotion ? nil : .snappy) { expandedWhenDone = false } } label: { Label("Collapse", systemImage: "chevron.up") } }
            if canSwap { Button(action: onSwap) { Label("Swap exercise", systemImage: "arrow.triangle.2.circlepath") } }
            Button(role: .destructive, action: onRemove) { Label("Remove from session", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.secondary)
        }
        .accessibilityLabel("\(entry.exerciseName) options")
    }

    /// Plates per side for the working weight, and a warm-up ramp for percent lifts.
    private var barHelper: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Stacked at accessibility sizes so the plate list and the button each get a full line.
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
            row {
                Image(systemName: "circle.grid.2x1.fill").foregroundStyle(Theme.orange).accessibilityHidden(true)
                if let plates = Plates.perSide(total: workingWeight, bar: bar, plates: Plates.available(for: unit)) {
                    Text("Per side: \(Plates.text(plates))").monospacedDigit()
                } else {
                    Text("Not loadable from standard plates")
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                if entry.role != .accessory {
                    Button(showWarmUp ? "Hide warm-up" : "Warm-up") { withAnimation(reduceMotion ? nil : .default) { showWarmUp.toggle() } }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.orange)
                }
            }
            .font(.caption)

            if showWarmUp {
                let steps = WarmUp.steps(workingWeight: workingWeight, bar: bar, increment: unit.defaultIncrement)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(steps) { step in
                        HStack {
                            Text("\(WeightFormat.string(step.weight)) \(unit.label) × \(step.reps)").monospacedDigit()
                            Spacer()
                            if let plates = Plates.perSide(total: step.weight, bar: bar, plates: Plates.available(for: unit)) {
                                Text(Plates.text(plates)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    Text("Then \(WeightFormat.string(workingWeight)) \(unit.label) for your working sets.").foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.leading, 24)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 12))
    }

    private var subtitle: String {
        let done = entry.completedSets.count
        var parts = ["\(done) of \(entry.sets.count) sets"]
        if let repRange { parts.append("\(repRange) reps") }
        return parts.joined(separator: " · ")
    }

    /// One tap to rate the last set. This is the number the max moves on.
    private func rirChips(for set: Binding<SetLog>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(isDone && needsRating ? "How many reps were left on that last set?" : "Last set RIR")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isDone && needsRating ? Theme.purple : Color.primary)
                if set.wrappedValue.targetRIR > 0 || entry.role != .accessory {
                    Text("target \(set.wrappedValue.targetRIR)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                ForEach(0...5, id: \.self) { value in
                    let selected = !needsRating && set.wrappedValue.rir == value
                    Button {
                        set.wrappedValue.rir = value
                        withAnimation(reduceMotion ? nil : .snappy) { onRated() }
                    } label: {
                        Text(value == 5 ? "5+" : "\(value)")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(selected ? Theme.purple : Theme.inset, in: Capsule())
                            .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(value == 5 ? "RIR 5 or more" : "RIR \(value)")
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            .sensoryFeedback(.selection, trigger: set.wrappedValue.rir)
            Text(needsRating ? "Tap one to rate the set. It sets next week's load." : Self.rirDescription(set.wrappedValue.rir))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    static func rirDescription(_ rir: Int) -> String {
        switch rir {
        case 0: return "Nothing left — that was a true max effort."
        case 1: return "One more rep was possible, barely."
        case 2: return "Two solid reps left in the tank."
        case 3: return "Three left. Hard but controlled."
        case 4: return "Four left. Comfortable."
        default: return "Five or more left. Easy."
        }
    }
}

// MARK: - Set Row

private struct SetRow: View {
    @Binding var set: SetLog
    let onCompleted: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var weightWidth: CGFloat = 72
    @ScaledMetric(relativeTo: .subheadline) private var repsWidth: CGFloat = 56

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Two lines at accessibility text sizes so nothing truncates.
                VStack(alignment: .leading, spacing: 6) {
                    HStack { number; Spacer(); check }
                    HStack(spacing: 8) { weightField; repsField }
                }
            } else {
                HStack(spacing: 8) {
                    number
                    weightField.frame(width: weightWidth)
                    repsField.frame(width: repsWidth)
                    Spacer(minLength: 0)
                    check
                }
            }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.vertical, 2)
        .opacity(set.isCompleted ? 0.7 : 1)
        .sensoryFeedback(.success, trigger: set.isCompleted) { _, completed in completed }
    }

    private var number: some View {
        Text(typeSize.isAccessibilitySize ? "Set \(set.setNumber)" : "\(set.setNumber)")
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(minWidth: 28, alignment: .leading)
    }

    private var weightField: some View {
        NumberField(value: $set.weight)
            .padding(6)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Set \(set.setNumber) weight")
    }

    private var repsField: some View {
        NumberField(value: Binding(get: { Double(set.reps) }, set: { set.reps = Int($0) }), integer: true)
            .padding(6)
            .background(Theme.inset, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("Set \(set.setNumber) reps")
    }

    private var check: some View {
        Button {
            set.isCompleted.toggle()
            if set.isCompleted { onCompleted() }
        } label: {
            Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(set.isCompleted ? Theme.green : Color.secondary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(set.isCompleted ? "Completed set \(set.setNumber)" : "Complete set \(set.setNumber)")
    }
}
