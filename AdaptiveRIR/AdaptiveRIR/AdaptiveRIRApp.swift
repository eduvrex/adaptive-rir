//
//  AdaptiveRIRApp.swift
//  AdaptiveRIR
//

import SwiftUI
import SwiftData

@main
struct AdaptiveRIRApp: App {
    let container: ModelContainer
    @StateObject private var store: AppStore
    @StateObject private var sync: SyncEngine
    @StateObject private var health = HealthManager()

    init() {
        let schema = Schema([
            PlanRecord.self,
            WorkoutLogRecord.self,
            CustomExerciseRecord.self,
            // Legacy entities, kept so pre-overhaul history can be imported.
            StoredWorkoutSession.self,
            StoredExerciseLog.self,
            StoredSetLog.self,
        ])
        let isUITest = CommandLine.arguments.contains("--uitest")
        let config = ModelConfiguration(isStoredInMemoryOnly: isUITest)
        if isUITest {
            for key in ["activeSessionDraft.v3", "hasOnboarded", "weightUnit"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let (container, storageWarning) = Self.makeContainer(schema: schema, configuration: config)
        #if DEBUG
        DemoSeeder.seedIfRequested(context: container.mainContext)
        #endif

        self.container = container
        _store = StateObject(wrappedValue: AppStore(context: container.mainContext, storageWarning: storageWarning))
        _sync = StateObject(wrappedValue: SyncEngine(context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(sync)
                .environmentObject(health)
        }
        .modelContainer(container)
    }

    /// The persistent container, or an in-memory one plus a warning the UI
    /// shows so the lifter knows nothing is being saved.
    private static func makeContainer(schema: Schema, configuration: ModelConfiguration) -> (ModelContainer, String?) {
        do {
            return (try ModelContainer(for: schema, configurations: [configuration]), nil)
        } catch {
            // Never delete the user's store on schema failure — back it up and
            // fall back to in-memory so the app stays usable.
            let backupLocation = backupStoreIfPresent(at: configuration.url)
            print(
                """
                AdaptiveRIR storage warning:
                Failed to open persistent store at \(configuration.url.path).
                Backup copy: \(backupLocation?.path ?? "not created")
                Falling back to an in-memory store.
                Underlying error: \(error)
                """
            )
            let fallbackConfig = ModelConfiguration(isStoredInMemoryOnly: true)
            let warning = "Your saved data couldn't be opened, so this session won't be saved. A copy of the store was kept"
                + (backupLocation.map { " at \($0.lastPathComponent)" } ?? "") + ". Import your JSON backup from Profile to recover."
            return (try! ModelContainer(for: schema, configurations: [fallbackConfig]), warning)
        }
    }

    private static func backupStoreIfPresent(at url: URL) -> URL? {
        let fileManager = FileManager.default
        let relatedFiles = [
            url,
            url.deletingPathExtension().appendingPathExtension("store-shm"),
            url.deletingPathExtension().appendingPathExtension("store-wal"),
        ]
        let existingFiles = relatedFiles.filter { fileManager.fileExists(atPath: $0.path) }
        guard !existingFiles.isEmpty else { return nil }

        let backupsDirectory = url.deletingLastPathComponent().appendingPathComponent("StoreBackups", isDirectory: true)
        let timestamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupDirectory = backupsDirectory.appendingPathComponent(timestamp, isDirectory: true)

        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            for file in existingFiles {
                let destination = backupDirectory.appendingPathComponent(file.lastPathComponent)
                if !fileManager.fileExists(atPath: destination.path) {
                    try fileManager.copyItem(at: file, to: destination)
                }
            }
            return backupDirectory
        } catch {
            print("AdaptiveRIR storage backup failed: \(error)")
            return nil
        }
    }
}
