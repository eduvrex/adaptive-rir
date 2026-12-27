//
//  AppStore.swift
//  AdaptiveRIR
//
//  Single observable source of truth: decodes records into domain objects,
//  runs the engine, and persists changes back (marking them for sync).
//

import Foundation
import SwiftData
import SwiftUI
import Combine

// MARK: - Active Session

struct ActiveSession: Codable, Hashable {
    var log: WorkoutLog
    /// Coaching line per exercise entry ID, carried over from the prescription.
    var guidance: [UUID: String] = [:]
    /// Rep-range display per exercise entry ID (e.g. "8–12").
    var repRanges: [UUID: String] = [:]
    /// Entries whose last-set RIR the lifter has rated. Optional so drafts
    /// saved before this field still load.
    var ratedEntryIDs: Set<UUID>? = nil

    func isRated(_ entryID: UUID) -> Bool { ratedEntryIDs?.contains(entryID) ?? false }
}

// MARK: - Store

@MainActor
final class AppStore: ObservableObject {

    private let context: ModelContext
    // ISO-8601 dates so the jsonb payloads synced to Supabase are readable by
    // any client, not just Foundation.
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    @Published var activePlan: TrainingPlan?
    @Published var archivedPlans: [TrainingPlan] = []      // newest first
    @Published var logs: [WorkoutLog] = []                 // newest first, in the display unit
    @Published var customExercises: [ExerciseDefinition] = []
    @Published var activeSession: ActiveSession?
    @Published var errorMessage: String?
    /// Records whose JSON couldn't be decoded; shown in Profile so silent loss is never silent.
    @Published var unreadableRecords = 0
    /// Set when the persistent store couldn't be opened and the app is running in memory.
    let storageWarning: String?

    private static let draftKey = "activeSessionDraft.v3"

    init(context: ModelContext, storageWarning: String? = nil) {
        self.context = context
        self.storageWarning = storageWarning
        migrateLegacyDataIfNeeded()
        loadAll()
        restoreDraft()
    }

    /// Unit chosen in Profile; logs are converted to it for display.
    var displayUnit: WeightUnit {
        WeightUnit(rawValue: UserDefaults.standard.string(forKey: "weightUnit") ?? "") ?? .kg
    }

    // MARK: - Loading

    func loadAll() {
        var unreadable = 0
        do {
            let planRecords = try context.fetch(FetchDescriptor<PlanRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
                .filter { $0.deletedAt == nil }
            let plans: [(record: PlanRecord, plan: TrainingPlan)] = planRecords.compactMap { record in
                guard let plan = try? decoder.decode(TrainingPlan.self, from: record.payload) else { unreadable += 1; return nil }
                return (record, plan)
            }
            activePlan = plans.first { $0.record.isActive }?.plan
            archivedPlans = plans.filter { !$0.record.isActive }.map(\.plan)

            let unit = displayUnit
            let logRecords = try context.fetch(
                FetchDescriptor<WorkoutLogRecord>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
            )
            logs = logRecords
                .filter { $0.deletedAt == nil }
                .compactMap { record in
                    guard let log = try? decoder.decode(WorkoutLog.self, from: record.payload) else { unreadable += 1; return nil }
                    return log.converted(to: unit)
                }

            let customRecords = try context.fetch(FetchDescriptor<CustomExerciseRecord>())
            customExercises = customRecords
                .filter { $0.deletedAt == nil }
                .compactMap { record in
                    guard let def = try? decoder.decode(ExerciseDefinition.self, from: record.payload) else { unreadable += 1; return nil }
                    return def
                }
        } catch {
            errorMessage = "Couldn't load your data: \(error.localizedDescription)"
        }
        unreadableRecords = unreadable
    }

    /// Called from Profile when the unit changes: the plan converts in place,
    /// logs are re-read into the new display unit.
    func unitDidChange(from old: WeightUnit, to new: WeightUnit) {
        convertActivePlan(from: old, to: new)
        loadAll()
    }

    private func migrateLegacyDataIfNeeded() {
        let existing = (try? context.fetchCount(FetchDescriptor<WorkoutLogRecord>())) ?? 0
        guard existing == 0 else { return }
        if LegacyImporter.importLegacySessions(context: context) > 0 { try? context.save() }
    }

    // MARK: - Exercise lookup

    var allExercises: [ExerciseDefinition] { ExerciseLibrary.all + customExercises }

    func exercise(id: String) -> ExerciseDefinition? {
        ExerciseLibrary.find(id) ?? customExercises.first { $0.id == id }
    }

    // MARK: - Plans

    func activatePlan(_ plan: TrainingPlan) {
        let planBeingReplaced = activePlan
        do {
            let records = try context.fetch(FetchDescriptor<PlanRecord>())
            for record in records where record.isActive {
                record.isActive = false
                record.updatedAt = Date()
                record.needsSync = true
            }
            let payload = try encoder.encode(plan)
            if let existing = records.first(where: { $0.id == plan.id }) {
                existing.payload = payload
                existing.isActive = true
                existing.updatedAt = Date()
                existing.needsSync = true
            } else {
                context.insert(PlanRecord(id: plan.id, name: plan.name, styleRaw: "strength_rir", isActive: true, payload: payload))
            }
            try context.save()
            activePlan = plan
            archivedPlans.removeAll { $0.id == plan.id }
            if let previous = planBeingReplaced, previous.id != plan.id { archivedPlans.insert(previous, at: 0) }
            writeBackup()
        } catch {
            errorMessage = "Couldn't save the plan: \(error.localizedDescription)"
        }
    }

    /// Bring an archived plan back exactly where it was left.
    func reactivatePlan(_ plan: TrainingPlan) {
        activatePlan(plan)
    }

    func updateActivePlan(_ plan: TrainingPlan) {
        do {
            try savePlanRecord(plan)
            try context.save()
            activePlan = plan
            writeBackup()
        } catch {
            errorMessage = "Couldn't update the plan: \(error.localizedDescription)"
        }
    }

    private func savePlanRecord(_ plan: TrainingPlan) throws {
        let planID = plan.id
        var descriptor = FetchDescriptor<PlanRecord>(predicate: #Predicate { $0.id == planID })
        descriptor.fetchLimit = 1
        guard let record = try context.fetch(descriptor).first else { return }
        record.payload = try encoder.encode(plan)
        record.name = plan.name
        record.updatedAt = Date()
        record.needsSync = true
    }

    func deactivateActivePlan() {
        guard let plan = activePlan else { return }
        do {
            let planID = plan.id
            var descriptor = FetchDescriptor<PlanRecord>(predicate: #Predicate { $0.id == planID })
            descriptor.fetchLimit = 1
            if let record = try context.fetch(descriptor).first {
                record.isActive = false
                record.updatedAt = Date()
                record.needsSync = true
                try context.save()
            }
            activePlan = nil
            archivedPlans.insert(plan, at: 0)
            writeBackup()
        } catch {
            errorMessage = "Couldn't archive the plan: \(error.localizedDescription)"
        }
    }

    /// Mark a plan day done without logging it (missed session).
    func skipDay(_ day: PlanDay) {
        guard let plan = activePlan else { return }
        updateActivePlan(PlanEngine.markDayDone(day.id, in: plan))
    }

    // MARK: - Workouts

    private var prescriptionCache: [UUID: (key: Int, rx: WorkoutPrescription)] = [:]

    /// Empty-bar weight the engine floors barbell loads at: the Profile
    /// setting, else the unit's standard bar (same rule as the workout screen).
    private var barWeight: Double {
        let custom = UserDefaults.standard.double(forKey: "barWeight")
        return custom > 0 ? custom : displayUnit.defaultBar
    }

    /// Memoized per day: the engine re-reads history for every accessory,
    /// and Today, Plan and the tab bar all ask for the same day each render.
    func prescription(for day: PlanDay) -> WorkoutPrescription? {
        guard let plan = activePlan else { return nil }
        let bar = barWeight
        var hasher = Hasher()
        hasher.combine(plan)
        hasher.combine(day)
        hasher.combine(logs.count)
        hasher.combine(logs.first?.id)
        hasher.combine(bar)
        let key = hasher.finalize()
        if let cached = prescriptionCache[day.id], cached.key == key { return cached.rx }
        let rx = PlanEngine.prescription(for: day, plan: plan, logs: logs, bar: bar)
        prescriptionCache[day.id] = (key, rx)
        return rx
    }

    func startWorkout(from prescription: WorkoutPrescription) {
        var session = ActiveSession(log: WorkoutLog(
            planID: prescription.planID,
            planDayID: prescription.planDayID,
            weekIndex: prescription.weekIndex,
            isDeload: prescription.isDeload,
            title: prescription.title,
            entries: [],
            unit: displayUnit.rawValue
        ))
        for exercise in prescription.exercises {
            let entry = ExerciseEntryLog(
                slotID: exercise.slotID,
                exerciseID: exercise.exerciseID,
                exerciseName: exercise.exerciseName,
                role: exercise.role,
                plannedSets: exercise.sets.count,
                trainingMax: exercise.role == .accessory ? nil : activePlan?.trainingMax(for: exercise.exerciseID),
                sets: exercise.sets.map { set in
                    SetLog(setNumber: set.setNumber, targetReps: set.targetReps, targetRIR: set.targetRIR,
                           targetWeight: set.targetWeight, reps: set.targetReps, weight: set.targetWeight, rir: set.targetRIR)
                }
            )
            session.log.entries.append(entry)
            session.guidance[entry.id] = exercise.guidance
            session.repRanges[entry.id] = exercise.repRangeText
        }
        activeSession = session
        persistDraft()
    }

    /// Free-form session not tied to a plan.
    func startFreestyleWorkout() {
        activeSession = ActiveSession(log: WorkoutLog(title: "Freestyle Session", entries: [], unit: displayUnit.rawValue))
        persistDraft()
    }

    /// Append an exercise to the live session with a sensible starting set count.
    func addExerciseToActiveSession(_ definition: ExerciseDefinition) {
        guard var session = activeSession else { return }
        let entry = ExerciseEntryLog(
            exerciseID: definition.id,
            exerciseName: definition.name,
            role: .accessory,
            sets: (1...3).map { SetLog(setNumber: $0, targetReps: definition.defaultRepLow, targetRIR: 2, reps: definition.defaultRepLow, rir: 2) }
        )
        session.log.entries.append(entry)
        session.repRanges[entry.id] = "\(definition.defaultRepLow)–\(definition.defaultRepHigh)"
        updateActiveSession(session)
    }

    func updateActiveSession(_ session: ActiveSession) {
        activeSession = session
        persistDraft()
    }

    func discardActiveSession() {
        activeSession = nil
        UserDefaults.standard.removeObject(forKey: Self.draftKey)
    }

    /// Save the live session, apply progression, and return what changed.
    @discardableResult
    func finishActiveSession() -> SessionSummary? {
        guard var session = activeSession else { return nil }
        session.log.endedAt = Date()
        let planBefore = activePlan
        do {
            let payload = try encoder.encode(session.log)
            context.insert(WorkoutLogRecord(id: session.log.id, planID: session.log.planID, startedAt: session.log.startedAt, payload: payload))

            if let plan = activePlan, session.log.planID == plan.id {
                let updated = PlanEngine.applyCompletedWorkout(session.log, to: plan)
                try savePlanRecord(updated)
                activePlan = updated
            }

            try context.save()
            let summary = SessionSummary.build(log: session.log, before: planBefore, after: activePlan, previousLogs: logs)
            logs.insert(session.log, at: 0)
            discardActiveSession()
            writeBackup()
            return summary
        } catch {
            errorMessage = "Couldn't save the workout: \(error.localizedDescription)"
            return nil
        }
    }

    /// Replace an accessory in the live session (equipment taken, etc.).
    /// Sets are kept but cleared, since the load no longer applies.
    func swapExerciseInActiveSession(entryID: UUID, with definition: ExerciseDefinition) {
        guard var session = activeSession, let index = session.log.entries.firstIndex(where: { $0.id == entryID }) else { return }
        var entry = session.log.entries[index]
        entry.exerciseID = definition.id
        entry.exerciseName = definition.name
        entry.role = .accessory
        entry.slotID = nil
        entry.plannedSets = nil
        entry.trainingMax = nil
        for i in entry.sets.indices {
            entry.sets[i].weight = 0
            entry.sets[i].targetWeight = 0
            entry.sets[i].reps = definition.defaultRepLow
            entry.sets[i].targetReps = definition.defaultRepLow
            entry.sets[i].isCompleted = false
        }
        session.log.entries[index] = entry
        session.guidance[entryID] = nil
        session.repRanges[entryID] = "\(definition.defaultRepLow)–\(definition.defaultRepHigh)"
        updateActiveSession(session)
    }

    func removeExerciseFromActiveSession(entryID: UUID) {
        guard var session = activeSession else { return }
        session.log.entries.removeAll { $0.id == entryID }
        updateActiveSession(session)
    }

    /// Convert the active plan's maxes and rounding when the unit changes.
    /// Logged workouts keep the numbers they were entered with.
    func convertActivePlan(from old: WeightUnit, to new: WeightUnit) {
        guard old != new, var plan = activePlan else { return }
        let convert = { (value: Double) in UnitConversion.convertMax(value, from: old, to: new) }
        plan.referenceMaxes = plan.referenceMaxes.mapValues(convert)
        plan.state.trainingMaxes = plan.state.trainingMaxes.mapValues(convert)
        plan.roundingIncrement = new.defaultIncrement
        updateActivePlan(plan)
    }

    func deleteLog(_ log: WorkoutLog) {
        do {
            let logID = log.id
            var descriptor = FetchDescriptor<WorkoutLogRecord>(predicate: #Predicate { $0.id == logID })
            descriptor.fetchLimit = 1
            if let record = try context.fetch(descriptor).first {
                record.deletedAt = Date()
                record.updatedAt = Date()
                record.needsSync = true
                try context.save()
            }
            logs.removeAll { $0.id == log.id }
            writeBackup()
        } catch {
            errorMessage = "Couldn't delete the workout: \(error.localizedDescription)"
        }
    }

    /// Undo for deleteLog: the record was only soft-deleted.
    func restoreLog(_ log: WorkoutLog) {
        do {
            let logID = log.id
            var descriptor = FetchDescriptor<WorkoutLogRecord>(predicate: #Predicate { $0.id == logID })
            descriptor.fetchLimit = 1
            if let record = try context.fetch(descriptor).first {
                record.deletedAt = nil
                record.updatedAt = Date()
                record.needsSync = true
                try context.save()
            }
            logs.append(log)
            logs.sort { $0.startedAt > $1.startedAt }
            writeBackup()
        } catch {
            errorMessage = "Couldn't restore the workout: \(error.localizedDescription)"
        }
    }

    // MARK: - Custom exercises

    func addCustomExercise(_ definition: ExerciseDefinition) {
        var def = definition
        def.isCustom = true
        do {
            context.insert(CustomExerciseRecord(id: def.id, payload: try encoder.encode(def)))
            try context.save()
            customExercises.append(def)
            writeBackup()
        } catch {
            errorMessage = "Couldn't save the exercise: \(error.localizedDescription)"
        }
    }

    // MARK: - Backup (second copy of everything)

    func makeBackup() -> AppBackup {
        AppBackup(
            unit: displayUnit.rawValue,
            plans: (activePlan.map { [$0] } ?? []) + archivedPlans,
            activePlanID: activePlan?.id,
            logs: logs,
            customExercises: customExercises
        )
    }

    /// Mirror the store to Application Support after every save. Failure
    /// here is never fatal: the SwiftData store is still the primary copy.
    private func writeBackup() {
        guard let url = BackupFile.automaticURL else { return }
        try? BackupFile.write(makeBackup(), to: url)
    }

    /// Fresh backup in the temp directory, for the share sheet.
    func exportBackupURL() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(BackupFile.fileName)
        do {
            try BackupFile.write(makeBackup(), to: url)
            return url
        } catch {
            errorMessage = "Couldn't write the backup: \(error.localizedDescription)"
            return nil
        }
    }

    /// Merge a backup in: anything whose id is unknown is added, nothing
    /// existing is overwritten. If no plan is active, the backup's is restored.
    @discardableResult
    func importBackup(from url: URL) -> (plans: Int, logs: Int, exercises: Int)? {
        do {
            let backup = try BackupFile.read(from: url)
            let existingPlans = Set(try context.fetch(FetchDescriptor<PlanRecord>()).map(\.id))
            let existingLogs = Set(try context.fetch(FetchDescriptor<WorkoutLogRecord>()).map(\.id))
            let existingExercises = Set(try context.fetch(FetchDescriptor<CustomExerciseRecord>()).map(\.id))
            var added = (plans: 0, logs: 0, exercises: 0)

            for plan in backup.plans where !existingPlans.contains(plan.id) {
                let makeActive = activePlan == nil && plan.id == backup.activePlanID
                context.insert(PlanRecord(id: plan.id, name: plan.name, styleRaw: "strength_rir", isActive: makeActive,
                                          payload: try encoder.encode(plan), createdAt: plan.createdAt))
                added.plans += 1
            }
            for log in backup.logs where !existingLogs.contains(log.id) {
                context.insert(WorkoutLogRecord(id: log.id, planID: log.planID, startedAt: log.startedAt, payload: try encoder.encode(log)))
                added.logs += 1
            }
            for def in backup.customExercises where !existingExercises.contains(def.id) {
                context.insert(CustomExerciseRecord(id: def.id, payload: try encoder.encode(def)))
                added.exercises += 1
            }
            try context.save()
            loadAll()
            writeBackup()
            return added
        } catch {
            errorMessage = "Couldn't read that backup: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Draft persistence (survives app restarts)

    private func persistDraft() {
        guard let session = activeSession, let data = try? encoder.encode(session) else { return }
        UserDefaults.standard.set(data, forKey: Self.draftKey)
    }

    private func restoreDraft() {
        guard let data = UserDefaults.standard.data(forKey: Self.draftKey),
              let session = try? decoder.decode(ActiveSession.self, from: data) else { return }
        activeSession = session
    }
}
