//
//  Records.swift
//  AdaptiveRIR
//
//  SwiftData persistence. Domain objects are Codable and stored as JSON
//  payloads inside thin records — the same shape they sync to Supabase
//  (jsonb columns), so local and cloud storage stay symmetrical.
//

import Foundation
import SwiftData

@Model
final class PlanRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var styleRaw: String
    var isActive: Bool
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool
    var payload: Data

    init(id: UUID, name: String, styleRaw: String, isActive: Bool, payload: Data, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.styleRaw = styleRaw
        self.isActive = isActive
        self.payload = payload
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.deletedAt = nil
        self.needsSync = true
    }
}

@Model
final class WorkoutLogRecord {
    @Attribute(.unique) var id: UUID
    var planID: UUID?
    var startedAt: Date
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool
    var payload: Data

    init(id: UUID, planID: UUID?, startedAt: Date, payload: Data) {
        self.id = id
        self.planID = planID
        self.startedAt = startedAt
        self.updatedAt = Date()
        self.deletedAt = nil
        self.needsSync = true
        self.payload = payload
    }
}

@Model
final class CustomExerciseRecord {
    @Attribute(.unique) var id: String
    var updatedAt: Date
    var deletedAt: Date?
    var needsSync: Bool
    var payload: Data

    init(id: String, payload: Data) {
        self.id = id
        self.updatedAt = Date()
        self.deletedAt = nil
        self.needsSync = true
        self.payload = payload
    }
}

// MARK: - Legacy models (schema-compatible with the pre-overhaul store,
// kept only so existing workout history can be imported once).

@Model
final class StoredWorkoutSession {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var lastSyncedAt: Date?
    var deletedAt: Date?
    var remoteID: String?
    var syncStatusRaw: String = "pendingUpload"
    var syncVersion: Int = 1
    var startedAt: Date = Date()
    var endedAt: Date = Date()
    var title: String = ""
    var weekGlobal: Int = 0
    var dayIndex: Int = 0
    var notes: String = ""
    var programWorkoutId: UUID?
    var userProfileId: UUID?
    var isEdited: Bool = false
    var editedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \StoredExerciseLog.session)
    var exercises: [StoredExerciseLog] = []

    init() {}
}

@Model
final class StoredExerciseLog {
    var id: UUID = UUID()
    var exerciseDefinitionId: UUID?
    var name: String = ""
    var orderIndex: Int = 0
    var isMainLift: Bool = false
    var exerciseCategory: String = "main"
    var notes: String = ""

    var session: StoredWorkoutSession?

    @Relationship(deleteRule: .cascade, inverse: \StoredSetLog.exercise)
    var sets: [StoredSetLog] = []

    init() {}
}

@Model
final class StoredSetLog {
    var id: UUID = UUID()
    var setNumber: Int = 0
    var plannedReps: Int = 0
    var plannedLoad: Double = 0
    var plannedRIR: Int = 0
    var actualReps: Int = 0
    var actualLoad: Double = 0
    var actualRIR: Int = 0

    var exercise: StoredExerciseLog?

    init() {}
}

// MARK: - Legacy import

enum LegacyImporter {

    /// Convert pre-overhaul sessions into WorkoutLog payloads. Runs once —
    /// callers should check for existing WorkoutLogRecords first.
    static func importLegacySessions(context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<StoredWorkoutSession>(sortBy: [SortDescriptor(\.startedAt)])
        guard let sessions = try? context.fetch(descriptor), !sessions.isEmpty else { return 0 }

        let encoder = JSONEncoder()
        var imported = 0

        for session in sessions where session.deletedAt == nil {
            let entries: [ExerciseEntryLog] = session.exercises
                .sorted { $0.orderIndex < $1.orderIndex }
                .map { exercise in
                    let role: SlotRole = exercise.isMainLift ? .main
                        : (exercise.exerciseCategory == "auxiliary" ? .auxiliary : .accessory)
                    let library = ExerciseLibrary.findByName(exercise.name)
                    return ExerciseEntryLog(
                        exerciseID: library?.id ?? "legacy-\(exercise.name.lowercased().replacingOccurrences(of: " ", with: "-"))",
                        exerciseName: exercise.name,
                        role: role,
                        sets: exercise.sets
                            .sorted { $0.setNumber < $1.setNumber }
                            .map { set in
                                SetLog(
                                    setNumber: set.setNumber,
                                    targetReps: set.plannedReps,
                                    targetRIR: set.plannedRIR,
                                    targetWeight: set.plannedLoad,
                                    reps: set.actualReps,
                                    weight: set.actualLoad,
                                    rir: set.actualRIR,
                                    isCompleted: set.actualReps > 0
                                )
                            },
                        notes: exercise.notes
                    )
                }

            let log = WorkoutLog(
                id: session.id,
                planID: nil,
                planDayID: nil,
                weekIndex: session.weekGlobal,
                title: session.title.isEmpty ? "Imported Workout" : session.title,
                startedAt: session.startedAt,
                endedAt: session.endedAt,
                entries: entries,
                notes: session.notes
            )

            guard let payload = try? encoder.encode(log) else { continue }
            context.insert(WorkoutLogRecord(id: log.id, planID: nil, startedAt: log.startedAt, payload: payload))
            imported += 1
        }

        return imported
    }
}
