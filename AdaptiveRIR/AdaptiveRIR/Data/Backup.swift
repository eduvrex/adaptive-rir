//
//  Backup.swift
//  AdaptiveRIR
//
//  A second copy of everything, as one readable JSON file. Written after
//  every save into Application Support (so it rides along in device backups
//  independently of the SwiftData store), exportable from Profile, and
//  importable on a new device without any account.
//

import Foundation

struct AppBackup: Codable {
    var version = 1
    var exportedAt = Date()
    var unit: String
    var plans: [TrainingPlan]
    var activePlanID: UUID?
    var logs: [WorkoutLog]
    var customExercises: [ExerciseDefinition]
}

enum BackupFile {
    static let fileName = "adaptive-rir-backup.json"

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// Application Support/AdaptiveRIR/adaptive-rir-backup.json
    static var automaticURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let directory = base.appendingPathComponent("AdaptiveRIR", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(fileName)
    }

    static func write(_ backup: AppBackup, to url: URL) throws {
        try encoder.encode(backup).write(to: url, options: .atomic)
    }

    static func read(from url: URL) throws -> AppBackup {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try decoder.decode(AppBackup.self, from: Data(contentsOf: url))
    }
}
