//
//  PlanView.swift
//  AdaptiveRIR
//
//  Active plan: week position, auto-regulated training maxes (editable),
//  and the training days.
//

import SwiftUI

struct PlanView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var showBuilder = false
    @State private var builderPrefill: TrainingPlan?
    @State private var showArchiveConfirm = false
    @State private var editingMaxID: String?
    @State private var editingMaxText = ""

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let plan = store.activePlan {
                    overviewCard(plan)
                    if plan.isCompleted { nextCycleCard(plan) }
                    thisWeekCard(plan)
                    maxesCard(plan)
                    daysCard(plan)
                    Button(role: .destructive) { showArchiveConfirm = true } label: {
                        Label("Archive this plan", systemImage: "archivebox")
                    }
                    .secondaryButton()
                } else {
                    emptyState
                }
            }
            .screen()
            .tabBarInset()
            .navigationTitle("Plan")
            .sheet(isPresented: $showBuilder) {
                PlanBuilderView(prefill: builderPrefill).environmentObject(store)
            }
            .confirmationDialog("Archive this plan? Your workout history stays.", isPresented: $showArchiveConfirm, titleVisibility: .visible) {
                Button("Archive plan", role: .destructive) { store.deactivateActivePlan() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Training max", isPresented: Binding(get: { editingMaxID != nil }, set: { if !$0 { editingMaxID = nil } })) {
                TextField(unit.label, text: $editingMaxText)
                    .keyboardType(.decimalPad)
                Button("Save") { saveEditedMax() }
                Button("Cancel", role: .cancel) { editingMaxID = nil }
            } message: {
                Text("Working weights for \(editingMaxName) are computed from this number.")
            }
        }
    }

    // MARK: - Empty

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "No active plan")
            Text("Build a program").font(.title2.bold())
            Text("Choose your lifts and a split. The engine handles progression from there — you just show up and log.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { showBuilder = true } label: { Label("Create a plan", systemImage: "plus") }
                .primaryButton()
        }
        .card()
    }

    // MARK: - Overview

    private func overviewCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: plan.splitName.isEmpty ? "Strength block" : plan.splitName)
            Text(plan.name).font(.title2.bold())
            HStack(spacing: 8) {
                Pill(text: "Week \(plan.state.weekIndex) of \(plan.totalWeeks)")
                if plan.isDeloadWeek { Pill(text: "Deload", color: Theme.purple) }
                Pill(text: "\(plan.days.count) days / week", color: .secondary)
            }
            cycleStrip(plan)
            HStack {
                Text("Three 7-week blocks, each ending on a deload (light cells).")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                NavigationLink {
                    BlockMapView(plan: plan)
                } label: {
                    HStack(spacing: 3) {
                        Text("Block map").font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(Theme.orange)
                }
            }
        }
        .card()
    }

    private func nextCycleCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Cycle complete")
            Text("Your maxes carry over. Start the next block from where this one ended.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                builderPrefill = plan
                showBuilder = true
            } label: {
                Label("Start next cycle", systemImage: "arrow.clockwise")
            }
            .primaryButton()
        }
        .card()
    }

    // MARK: - This week

    /// Every day of the current week with its percent-based loads, so the
    /// gym week can be planned at a glance.
    private func thisWeekCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(Theme.orange).frame(width: 7, height: 7)
                SectionLabel(text: "This week · week \(plan.state.weekIndex)")
            }
            ForEach(plan.days) { day in
                let done = plan.state.completedDayIDsThisWeek.contains(day.id)
                let lifts = store.prescription(for: day)?.exercises.filter { $0.role != .accessory } ?? []
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(done ? Theme.green : Color.secondary)
                        .padding(.top, 2)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(day.title).font(.subheadline.weight(.semibold))
                            if let weekday = day.weekday { Pill(text: Weekday.short(weekday), color: .secondary) }
                        }
                        Text(lifts.isEmpty
                             ? "\(day.slots.count) accessories"
                             : lifts.map { "\($0.exerciseName) \(WeightFormat.string($0.sets.first?.targetWeight ?? 0))×\($0.sets.first?.targetReps ?? 0)" }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 5)
                .opacity(done ? 0.6 : 1)
                .accessibilityElement(children: .combine)
                .accessibilityValue(done ? "Done" : "Not done yet")
                if day.id != plan.days.last?.id { Divider() }
            }
        }
        .card()
    }

    /// One cell per week: done, current, upcoming; deload weeks lighter.
    private func cycleStrip(_ plan: TrainingPlan) -> some View {
        HStack(spacing: 3) {
            ForEach(1...max(1, plan.totalWeeks), id: \.self) { week in
                let isDeload = plan.isDeload(week: week)
                let color: Color = week < plan.state.weekIndex ? Theme.orange
                    : week == plan.state.weekIndex ? Theme.green : Theme.inset
                RoundedRectangle(cornerRadius: 2)
                    .fill(color.opacity(isDeload ? 0.45 : 1))
                    .frame(height: week == plan.state.weekIndex ? 14 : 10)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cycle progress")
        .accessibilityValue("Week \(min(plan.state.weekIndex, plan.totalWeeks)) of \(plan.totalWeeks)\(plan.isDeloadWeek ? ", deload week" : "")\(plan.isCompleted ? ", cycle complete" : "")")
    }

    // MARK: - Training maxes

    private func maxesCard(_ plan: TrainingPlan) -> some View {
        let columns = typeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Training maxes · tap to edit")
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(plan.percentBasedExerciseIDs, id: \.self) { exerciseID in
                    let current = plan.trainingMax(for: exerciseID)
                    let delta = current - (plan.referenceMaxes[exerciseID] ?? current)
                    let isCore = CoreLift.parent(of: exerciseID)?.exerciseID == exerciseID
                    Button {
                        editingMaxID = exerciseID
                        editingMaxText = WeightFormat.string(current)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Circle().fill(isCore ? Theme.orange : Theme.purple).frame(width: 7, height: 7)
                                Text(store.exercise(id: exerciseID)?.name ?? exerciseID)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                                    .foregroundStyle(.primary)
                            }
                            Numeral(value: WeightFormat.string(current), unit: unit.label, size: 26)
                            Text(abs(delta) >= 0.1
                                 ? "\(delta > 0 ? "+" : "−")\(WeightFormat.string(abs(delta))) this cycle"
                                 : (isCore ? "As entered" : "Seeded"))
                                .font(.caption2)
                                .foregroundStyle(abs(delta) >= 0.1 ? (delta > 0 ? Theme.green : Theme.red) : Color.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Theme.inset, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Edits this training max")
                }
            }
        }
        .card()
    }

    private var editingMaxName: String {
        editingMaxID.flatMap { store.exercise(id: $0)?.name } ?? "this lift"
    }

    private func saveEditedMax() {
        defer { editingMaxID = nil }
        let text = editingMaxText.trimmingCharacters(in: .whitespaces)
        guard let plan = store.activePlan, let id = editingMaxID, !text.isEmpty else { return }
        let value = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
        if let updated = PlanEngine.settingMax(value, for: id, in: plan) {
            store.updateActivePlan(updated)
        } else {
            store.errorMessage = "\"\(text)\" isn't a usable training max. Enter a weight above zero."
        }
    }

    // MARK: - Days

    private func daysCard(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Training days")
            ForEach(plan.days) { day in
                NavigationLink {
                    PlanDayEditor(dayID: day.id).environmentObject(store)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(day.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                if plan.state.completedDayIDsThisWeek.contains(day.id) {
                                    Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Theme.green)
                                        .accessibilityLabel("Done this week")
                                }
                            }
                            Text(day.slots.map(\.exerciseName).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .card()
    }
}

// MARK: - Day Editor

struct PlanDayEditor: View {
    @EnvironmentObject var store: AppStore
    let dayID: UUID

    private var dayBinding: Binding<PlanDay>? {
        guard let plan = store.activePlan, let index = plan.days.firstIndex(where: { $0.id == dayID }) else { return nil }
        return Binding(
            get: {
                guard let current = store.activePlan, current.days.indices.contains(index) else { return plan.days[index] }
                return current.days[index]
            },
            set: { newValue in
                guard var updated = store.activePlan, updated.days.indices.contains(index) else { return }
                updated.days[index] = newValue
                store.updateActivePlan(updated)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let binding = dayBinding {
                DayEditorCard(day: binding).environmentObject(store)
            }
        }
        .screen()
        .tabBarInset()
        .navigationTitle(store.activePlan?.days.first { $0.id == dayID }?.title ?? "Day")
        .navigationBarTitleDisplayMode(.inline)
    }
}
