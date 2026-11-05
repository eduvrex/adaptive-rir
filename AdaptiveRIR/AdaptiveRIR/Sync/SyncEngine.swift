//
//  SyncEngine.swift
//  AdaptiveRIR
//
//  Push-then-pull sync between local SwiftData records and Supabase tables.
//  Last-write-wins on updated_at. Payloads travel as jsonb so any client can
//  read them.
//

import Foundation
import SwiftData
import Combine

@MainActor
final class SyncEngine: ObservableObject {

    @Published var isSyncing = false
    @Published var lastSyncedAt: Date? {
        didSet { UserDefaults.standard.set(lastSyncedAt, forKey: "sync.lastSyncedAt") }
    }
    @Published var lastError: String?

    private let client = SupabaseClient.shared
    private let context: ModelContext

    private let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(context: ModelContext) {
        self.context = context
        lastSyncedAt = UserDefaults.standard.object(forKey: "sync.lastSyncedAt") as? Date
    }

    func syncNow(store: AppStore) async {
        guard client.isConfigured, client.isSignedIn else {
            lastError = SupabaseError.notConfigured.errorDescription
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        lastError = nil

        do {
            try await pushPlans()
            try await pushLogs()
            try await pushCustomExercises()
            try await pull()
            try context.save()
            lastSyncedAt = Date()
            store.loadAll()
        } catch {
            lastError = error.localizedDescription
        }

        isSyncing = false
    }

    // MARK: - Push

    private func payloadJSON(_ data: Data) -> Any {
        (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    private func pushPlans() async throws {
        guard let userID = client.session?.userID else { return }
        let records = try context.fetch(FetchDescriptor<PlanRecord>(predicate: #Predicate { $0.needsSync }))
        let rows: [[String: Any]] = records.map { record in
            [
                "id": record.id.uuidString.lowercased(),
                "user_id": userID,
                "name": record.name,
                "style": record.styleRaw,
                "is_active": record.isActive,
                "data": payloadJSON(record.payload),
                "created_at": isoFormatter.string(from: record.createdAt),
                "updated_at": isoFormatter.string(from: record.updatedAt),
                "deleted_at": record.deletedAt.map { isoFormatter.string(from: $0) } as Any,
            ]
        }
        try await client.upsert(table: "plans", rows: rows)
        for record in records { record.needsSync = false }
    }

    private func pushLogs() async throws {
        guard let userID = client.session?.userID else { return }
        let records = try context.fetch(FetchDescriptor<WorkoutLogRecord>(predicate: #Predicate { $0.needsSync }))
        let rows: [[String: Any]] = records.map { record in
            [
                "id": record.id.uuidString.lowercased(),
                "user_id": userID,
                "plan_id": record.planID?.uuidString.lowercased() as Any,
                "started_at": isoFormatter.string(from: record.startedAt),
                "data": payloadJSON(record.payload),
                "updated_at": isoFormatter.string(from: record.updatedAt),
                "deleted_at": record.deletedAt.map { isoFormatter.string(from: $0) } as Any,
            ]
        }
        try await client.upsert(table: "workout_logs", rows: rows)
        for record in records { record.needsSync = false }
    }

    private func pushCustomExercises() async throws {
        guard let userID = client.session?.userID else { return }
        let records = try context.fetch(FetchDescriptor<CustomExerciseRecord>(predicate: #Predicate { $0.needsSync }))
        let rows: [[String: Any]] = records.map { record in
            [
                "id": record.id,
                "user_id": userID,
                "data": payloadJSON(record.payload),
                "updated_at": isoFormatter.string(from: record.updatedAt),
                "deleted_at": record.deletedAt.map { isoFormatter.string(from: $0) } as Any,
            ]
        }
        try await client.upsert(table: "custom_exercises", rows: rows)
        for record in records { record.needsSync = false }
    }

    // MARK: - Pull

    private func date(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        return isoFormatter.date(from: string)
            ?? ISO8601DateFormatter().date(from: string)
    }

    private func payloadData(_ value: Any?) -> Data? {
        guard let value else { return nil }
        return try? JSONSerialization.data(withJSONObject: value)
    }

    private func pull() async throws {
        let since = lastSyncedAt

        for row in try await client.fetch(table: "plans", since: since) {
            guard let idString = row["id"] as? String, let id = UUID(uuidString: idString),
                  let payload = payloadData(row["data"]),
                  let remoteUpdated = date(row["updated_at"]) else { continue }

            var descriptor = FetchDescriptor<PlanRecord>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            if let local = try context.fetch(descriptor).first {
                guard remoteUpdated > local.updatedAt else { continue }
                local.payload = payload
                local.name = row["name"] as? String ?? local.name
                local.isActive = row["is_active"] as? Bool ?? local.isActive
                local.updatedAt = remoteUpdated
                local.deletedAt = date(row["deleted_at"])
                local.needsSync = false
            } else {
                let record = PlanRecord(
                    id: id,
                    name: row["name"] as? String ?? "Plan",
                    styleRaw: row["style"] as? String ?? "strength_rir",
                    isActive: row["is_active"] as? Bool ?? false,
                    payload: payload
                )
                record.updatedAt = remoteUpdated
                record.deletedAt = date(row["deleted_at"])
                record.needsSync = false
                context.insert(record)
            }
        }

        for row in try await client.fetch(table: "workout_logs", since: since) {
            guard let idString = row["id"] as? String, let id = UUID(uuidString: idString),
                  let payload = payloadData(row["data"]),
                  let remoteUpdated = date(row["updated_at"]) else { continue }

            var descriptor = FetchDescriptor<WorkoutLogRecord>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            if let local = try context.fetch(descriptor).first {
                guard remoteUpdated > local.updatedAt else { continue }
                local.payload = payload
                local.updatedAt = remoteUpdated
                local.deletedAt = date(row["deleted_at"])
                local.needsSync = false
            } else {
                let record = WorkoutLogRecord(
                    id: id,
                    planID: (row["plan_id"] as? String).flatMap(UUID.init(uuidString:)),
                    startedAt: date(row["started_at"]) ?? Date(),
                    payload: payload
                )
                record.updatedAt = remoteUpdated
                record.deletedAt = date(row["deleted_at"])
                record.needsSync = false
                context.insert(record)
            }
        }

        for row in try await client.fetch(table: "custom_exercises", since: since) {
            guard let id = row["id"] as? String,
                  let payload = payloadData(row["data"]),
                  let remoteUpdated = date(row["updated_at"]) else { continue }

            var descriptor = FetchDescriptor<CustomExerciseRecord>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            if let local = try context.fetch(descriptor).first {
                guard remoteUpdated > local.updatedAt else { continue }
                local.payload = payload
                local.updatedAt = remoteUpdated
                local.deletedAt = date(row["deleted_at"])
                local.needsSync = false
            } else {
                let record = CustomExerciseRecord(id: id, payload: payload)
                record.updatedAt = remoteUpdated
                record.deletedAt = date(row["deleted_at"])
                record.needsSync = false
                context.insert(record)
            }
        }
    }
}
