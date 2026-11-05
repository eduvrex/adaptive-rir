//
//  PlanBuilderView.swift
//  AdaptiveRIR
//
//  Plan creation: lifts + maxes → split → review & name.
//

import SwiftUI

struct PlanBuilderView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    /// Called after the plan is saved (onboarding uses it to finish).
    var onCreated: (() -> Void)? = nil
    /// A finished plan to start the next cycle from: its lifts and current maxes.
    var prefill: TrainingPlan? = nil

    private enum Step { case lifts, split, review }

    @State private var step: Step = .lifts
    @State private var selectedLifts: Set<CoreLift> = Set(CoreLift.allCases)
    @State private var maxes: [CoreLift: Double] = [:]
    @State private var entersSingleAtRPE8 = false
    @State private var daysPerWeek = 4
    @State private var split: SplitTemplate?
    @State private var days: [PlanDay] = []
    @State private var planName = ""

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                switch step {
                case .lifts: liftsStep
                case .split: splitStep
                case .review: reviewStep
                }
            }
            .screen()
            .navigationTitle(prefill == nil ? "New Plan" : "Next Cycle")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard let prefill, maxes.isEmpty else { return }
                selectedLifts = Set(prefill.coreLifts)
                for lift in prefill.coreLifts {
                    maxes[lift] = LoadRounding.round(prefill.trainingMax(for: lift.exerciseID), increment: 0.5)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .keyboard) {
                    HStack {
                        Spacer()
                        Button("Done") { Keyboard.dismiss() }
                    }
                }
            }
        }
    }

    // MARK: - Step 1: Lifts & maxes

    private var liftsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader("Step 1 of 3", "Your lifts",
                       "Turn on the lifts you train and enter a recent max for each. Variations are seeded from these; every max stays editable in the Plan tab.")

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "What are you entering?")
                Picker("Entry", selection: $entersSingleAtRPE8) {
                    Text("1RM").tag(false)
                    Text("Single @ RPE 8").tag(true)
                }
                .pickerStyle(.segmented)
                Text(entersSingleAtRPE8
                     ? "A single you could have done 2 more reps with. The max is set to that weight ÷ 0.9."
                     : "Your best recent single. If unsure, estimate low — the plan corrects itself within a few weeks.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .card()

            VStack(spacing: 0) {
                ForEach(CoreLift.allCases) { lift in
                    liftRow(lift)
                    if lift != CoreLift.allCases.last { Divider() }
                }
            }
            .card()

            Button {
                step = .split
            } label: {
                Label("Continue", systemImage: "arrow.right")
            }
            .primaryButton()
            .disabled(!liftsValid)
            .accessibilityIdentifier("continueLifts")
        }
    }

    private func liftRow(_ lift: CoreLift) -> some View {
        let isOn = Binding(
            get: { selectedLifts.contains(lift) },
            set: { on in if on { selectedLifts.insert(lift) } else { selectedLifts.remove(lift) } }
        )
        return HStack(spacing: 12) {
            Toggle(lift.title, isOn: isOn)
                .font(.subheadline.weight(.semibold))
            if selectedLifts.contains(lift) {
                NumberField(value: Binding(get: { maxes[lift] ?? 0 }, set: { maxes[lift] = $0 }), placeholder: entersSingleAtRPE8 ? "@8" : "1RM", alignment: .trailing)
                    .frame(width: 72)
                    .padding(8)
                    .background(Theme.inset, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("max-\(lift.rawValue)")
                Text(unit.label).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
    }

    private var liftsValid: Bool {
        !selectedLifts.isEmpty && selectedLifts.allSatisfy { (maxes[$0] ?? 0) > 0 }
    }

    // MARK: - Step 2: Split

    private var splitStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader("Step 2 of 3", "Your week", "How many days can you train? Pick a layout and every exercise stays editable.")

            ForEach(SplitCatalog.presets) { splitCard($0) }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Days per week")
                Picker("Days per week", selection: $daysPerWeek) {
                    ForEach(SplitCatalog.frequencies, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .card()

            ForEach(SplitCatalog.splits(daysPerWeek: daysPerWeek)) { splitCard($0) }

            backButton { step = .lifts }
        }
    }

    private func splitCard(_ candidate: SplitTemplate) -> some View {
        Button {
            choose(candidate)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(candidate.name).font(.headline).foregroundStyle(.primary)
                    if candidate.preset != nil { Pill(text: "Ready-made", color: Theme.orange) }
                }
                Text(candidate.summary).font(.subheadline).foregroundStyle(.secondary)
                Text(candidate.dayTitles.joined(separator: " · ")).font(.caption).foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("split-\(candidate.id)")
    }

    private func choose(_ candidate: SplitTemplate) {
        split = candidate
        let lifts = CoreLift.allCases.filter(selectedLifts.contains)
        days = SplitCatalog.planDays(split: candidate, coreLifts: lifts)
        let weekdays = Weekday.defaults(count: days.count)
        for index in days.indices where index < weekdays.count { days[index].weekday = weekdays[index] }
        if planName.isEmpty { planName = "\(candidate.name) Block" }
        step = .review
    }

    // MARK: - Step 3: Review

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader("Step 3 of 3", "Review your week", "Pick the weekday for each session, swap or remove accessories, drop a variation you don't want. Core lifts stay put.")

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Plan name")
                TextField("Plan name", text: $planName)
                    .textFieldStyle(.roundedBorder)
            }
            .card()

            ForEach(days.indices, id: \.self) { index in
                let up: (() -> Void)? = index > 0 ? { withAnimation { days.swapAt(index, index - 1) } } : nil
                let down: (() -> Void)? = index < days.count - 1 ? { withAnimation { days.swapAt(index, index + 1) } } : nil
                DayEditorCard(day: $days[index], onMoveUp: up, onMoveDown: down)
            }

            Button {
                createPlan()
            } label: {
                Label("Create plan", systemImage: "checkmark")
            }
            .primaryButton()
            .disabled(planName.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("createPlanConfirm")

            backButton { step = .split }
        }
    }

    private func createPlan() {
        let increment = unit.defaultIncrement
        let lifts = CoreLift.allCases.filter(selectedLifts.contains)
        let coreMaxes = maxes
            .filter { selectedLifts.contains($0.key) }
            .mapValues { entersSingleAtRPE8 ? LoadRounding.round($0 / PlanEngine.singleAtRPE8Ratio, increment: increment) : $0 }
        var plan = TrainingPlan(
            name: planName.trimmingCharacters(in: .whitespaces),
            splitName: split?.name ?? "",
            days: days,
            coreLifts: lifts,
            referenceMaxes: PlanEngine.seedReferenceMaxes(coreMaxes: coreMaxes, increment: increment),
            roundingIncrement: increment
        )
        plan.state.trainingMaxes = plan.referenceMaxes
        store.activatePlan(plan)
        onCreated?()
        dismiss()
    }

    // MARK: - Helpers

    private func stepHeader(_ eyebrow: String, _ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: eyebrow)
            Text(title).font(.title.bold())
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func backButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label("Back", systemImage: "arrow.left") }
            .secondaryButton()
    }
}

// MARK: - Day editor card (shared with the Plan tab)

struct DayEditorCard: View {
    @EnvironmentObject var store: AppStore
    @Binding var day: PlanDay
    /// Reordering, offered by the builder's review step; nil hides the arrows.
    var onMoveUp: (() -> Void)? = nil
    var onMoveDown: (() -> Void)? = nil

    @State private var swappingSlotID: UUID?
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Day name", text: $day.title)
                    .font(.headline)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Day name")
                weekdayMenu
                if onMoveUp != nil || onMoveDown != nil {
                    Button { onMoveUp?() } label: { Image(systemName: "chevron.up") }
                        .disabled(onMoveUp == nil)
                        .accessibilityLabel("Move day earlier")
                    Button { onMoveDown?() } label: { Image(systemName: "chevron.down") }
                        .disabled(onMoveDown == nil)
                        .accessibilityLabel("Move day later")
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))

            ForEach(day.slots) { slot in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(slot.exerciseName).font(.subheadline.weight(.semibold))
                        HStack(spacing: 4) {
                            if slot.role == .accessory { setsMenu(for: slot) }
                            Text(subtitle(slot)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if slot.role == .accessory {
                        Button { swappingSlotID = slot.id } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderless)
                    } else {
                        Pill(text: slot.role.label, color: slot.role.color)
                    }
                    if slot.role != .main {
                        Button(role: .destructive) {
                            day.slots.removeAll { $0.id == slot.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(day.slots.count == 1)   // a day always keeps one exercise
                    }
                }
                .padding(.vertical, 6)
                Divider()
            }

            Button { adding = true } label: { Label("Add accessory", systemImage: "plus") }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .card()
        .sheet(isPresented: Binding(get: { swappingSlotID != nil }, set: { if !$0 { swappingSlotID = nil } })) {
            ExercisePickerView { definition in
                if let id = swappingSlotID, let index = day.slots.firstIndex(where: { $0.id == id }) {
                    day.slots[index].exerciseID = definition.id
                    day.slots[index].exerciseName = definition.name
                    day.slots[index].repLow = definition.defaultRepLow
                    day.slots[index].repHigh = definition.defaultRepHigh
                }
                swappingSlotID = nil
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $adding) {
            ExercisePickerView { definition in
                day.slots.append(ExerciseSlot(
                    exerciseID: definition.id, exerciseName: definition.name, role: .accessory,
                    repLow: definition.defaultRepLow, repHigh: definition.defaultRepHigh, sets: 3
                ))
                adding = false
            }
            .environmentObject(store)
        }
    }

    /// Which weekday this session is for; "Any day" keeps the plan order only.
    private var weekdayMenu: some View {
        Menu {
            Picker("Weekday", selection: $day.weekday) {
                Text("Any day").tag(Int?.none)
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(Weekday.long($0)).tag(Int?.some($0)) }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "calendar")
                Text(day.weekday.map(Weekday.short) ?? "Any day")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.orange)
        }
        .accessibilityLabel("\(day.title) weekday")
    }

    /// Working sets for an accessory, 1–5. Deload weeks still take one off (never below one).
    private func setsMenu(for slot: ExerciseSlot) -> some View {
        Menu {
            Picker("Working sets", selection: setsBinding(for: slot.id)) {
                ForEach(1...5, id: \.self) { Text(setsLabel($0)).tag($0) }
            }
        } label: {
            HStack(spacing: 2) {
                Text(setsLabel(slot.sets))
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.orange)
        }
        .accessibilityLabel("\(slot.exerciseName) working sets")
        .accessibilityIdentifier("slot-sets-\(slot.exerciseID)")
    }

    private func setsBinding(for slotID: UUID) -> Binding<Int> {
        Binding(
            get: { day.slots.first { $0.id == slotID }?.sets ?? 3 },
            set: { newValue in
                if let index = day.slots.firstIndex(where: { $0.id == slotID }) { day.slots[index].sets = newValue }
            }
        )
    }

    private func setsLabel(_ count: Int) -> String { count == 1 ? "1 set" : "\(count) sets" }

    private func subtitle(_ slot: ExerciseSlot) -> String {
        switch slot.role {
        case .main: return "5 sets · % of your 1RM · drives the training max"
        case .auxiliary: return "5 sets · % of a seeded max"
        case .accessory: return "· \(slot.repLow)–\(slot.repHigh) reps"
        }
    }
}
