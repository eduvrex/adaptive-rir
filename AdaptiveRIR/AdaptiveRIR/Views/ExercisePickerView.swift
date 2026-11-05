//
//  ExercisePickerView.swift
//  AdaptiveRIR
//
//  Searchable exercise library with muscle filter and custom exercise creation.
//

import SwiftUI

struct ExercisePickerView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let onSelect: (ExerciseDefinition) -> Void

    @State private var searchText = ""
    @State private var muscleFilter: MuscleGroup?
    @State private var showNewExercise = false
    @State private var detail: ExerciseDefinition?

    private var filtered: [ExerciseDefinition] {
        var result = store.allExercises
        if let muscle = muscleFilter {
            result = result.filter { $0.primaryMuscles.contains(muscle) || $0.secondaryMuscles.contains(muscle) }
        }
        if !searchText.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        return result.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("All", isSelected: muscleFilter == nil) { muscleFilter = nil }
                            ForEach(MuscleGroup.allCases) { muscle in
                                chip(muscle.shortName, isSelected: muscleFilter == muscle) {
                                    muscleFilter = muscleFilter == muscle ? nil : muscle
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                }

                Section {
                    ForEach(filtered) { definition in
                        HStack(spacing: 8) {
                            Button {
                                onSelect(definition)
                                dismiss()
                            } label: {
                                ExerciseRow(definition: definition)
                            }
                            .buttonStyle(.plain)
                            Button { detail = definition } label: {
                                Image(systemName: "info.circle").foregroundStyle(Theme.orange)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("About \(definition.name)")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search exercises")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showNewExercise = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $detail) { definition in
                ExerciseDetailView(definition: definition).environmentObject(store)
            }
            .sheet(isPresented: $showNewExercise) {
                NewExerciseSheet { definition in
                    store.addCustomExercise(definition)
                    onSelect(definition)
                    dismiss()
                }
            }
        }
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.orange : Theme.inset, in: Capsule())
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct ExerciseRow: View {
    let definition: ExerciseDefinition

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(definition.name).font(.subheadline.weight(.semibold))
                if definition.isCustom { Pill(text: "Custom", color: Theme.purple) }
            }
            Text("\(definition.primaryMuscles.map(\.shortName).joined(separator: ", ")) · \(definition.equipment.displayName) · \(definition.defaultRepLow)–\(definition.defaultRepHigh) reps")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

// MARK: - New custom exercise

private struct NewExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCreate: (ExerciseDefinition) -> Void

    @State private var name = ""
    @State private var primaryMuscle: MuscleGroup = .chest
    @State private var equipment: Equipment = .machine
    @State private var mechanic: Mechanic = .isolation
    @State private var repLow = 8
    @State private var repHigh = 12

    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    TextField("Name", text: $name)
                    Picker("Primary muscle", selection: $primaryMuscle) {
                        ForEach(MuscleGroup.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Equipment", selection: $equipment) {
                        ForEach(Equipment.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Type", selection: $mechanic) {
                        Text("Compound").tag(Mechanic.compound)
                        Text("Isolation").tag(Mechanic.isolation)
                    }
                }
                Section("Default rep range") {
                    Stepper("Low: \(repLow)", value: $repLow, in: 1...30)
                    Stepper("High: \(repHigh)", value: $repHigh, in: repLow...40)
                }
            }
            .navigationTitle("New Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(ExerciseDefinition(
                            id: UUID().uuidString,
                            name: name.trimmingCharacters(in: .whitespaces),
                            primaryMuscles: [primaryMuscle], secondaryMuscles: [],
                            equipment: equipment,
                            pattern: mechanic == .compound ? .horizontalPush : .isolation,
                            mechanic: mechanic,
                            defaultRepLow: repLow, defaultRepHigh: max(repLow, repHigh),
                            isCustom: true
                        ))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
