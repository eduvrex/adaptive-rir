//
//  ProfileView.swift
//  AdaptiveRIR
//
//  Profile tab: workout history, units, rest timer, appearance, optional cloud account, about.
//

import SwiftUI
import UniformTypeIdentifiers

enum AppLinks {
    static let privacyPolicy = URL(string: "https://edush-akrov.github.io/AdaptiveRIR2026/privacy-policy")!
    static let support = URL(string: "https://edush-akrov.github.io/AdaptiveRIR2026/support")!
}

struct ProfileView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var sync: SyncEngine
    @EnvironmentObject var health: HealthManager
    @AppStorage("healthSync") private var healthSync = false

    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue
    @AppStorage("restSeconds") private var restSeconds = 120
    @AppStorage("barWeight") private var barWeight = 0.0   // 0 = the unit's standard bar
    @AppStorage("restAlerts") private var restAlerts = true
    @AppStorage("appAppearance") private var appearanceRaw = AppAppearance.dark.rawValue
    @State private var exportURL: URL?

    @State private var email = ""
    @State private var password = ""
    @State private var isSignedIn = SupabaseClient.shared.isSignedIn
    @State private var authBusy = false
    @State private var authMessage: String?
    @State private var showDeleteAccount = false
    @State private var showImporter = false
    @State private var importMessage: String?
    @State private var backupURL: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        HistoryView().environmentObject(store)
                    } label: {
                        HStack {
                            Label("Workout history", systemImage: "clock.arrow.circlepath")
                            Spacer()
                            Text("\(store.logs.count)").foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("historyLink")
                }

                Section {
                    Picker("Weight unit", selection: $weightUnitRaw) {
                        ForEach(WeightUnit.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("Bar weight")
                        Spacer()
                        NumberField(value: $barWeight, placeholder: WeightFormat.string(unit.defaultBar), alignment: .trailing)
                            .frame(width: 64)
                        Text(unit.label).foregroundStyle(.secondary)
                    }

                    Picker("Rest timer", selection: $restSeconds) {
                        Text("1:00").tag(60)
                        Text("1:30").tag(90)
                        Text("2:00").tag(120)
                        Text("3:00").tag(180)
                        Text("4:00").tag(240)
                    }

                    Toggle("Rest alerts", isOn: $restAlerts)

                    Picker("Appearance", selection: $appearanceRaw) {
                        ForEach(AppAppearance.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } header: {
                    Text("Training")
                } footer: {
                    Text("Rest alerts send one notification when the timer ends while the app is in the background. iOS asks for permission the first time.")
                }

                if health.isAvailable {
                    Section {
                        Toggle("Save workouts to Apple Health", isOn: $healthSync)
                        if healthSync {
                            LabeledContent("Access", value: health.isAuthorized ? "Granted" : "Not granted")
                            if !health.isAuthorized {
                                Button("Open Health permissions") { Task { _ = await health.requestAuthorization() } }
                            }
                        }
                    } header: {
                        Text("Apple Health")
                    } footer: {
                        Text("Each finished session is saved as a strength-training workout. While you train, heart rate from AirPods Pro 3 or an Apple Watch shows in the session bar and is stored with the workout.")
                    }
                    .onChange(of: healthSync) { _, on in
                        if on { Task { _ = await health.requestAuthorization() } }
                    }
                }

                if !store.archivedPlans.isEmpty {
                    Section("Previous plans") {
                        ForEach(store.archivedPlans) { plan in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(plan.name).font(.subheadline.weight(.semibold))
                                    Text("Week \(min(plan.state.weekIndex, plan.totalWeeks)) of \(plan.totalWeeks)\(plan.isCompleted ? " · completed" : "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Reactivate") { store.reactivatePlan(plan) }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section {
                    Button {
                        backupURL = store.exportBackupURL()
                    } label: {
                        Label("Export full backup (JSON)", systemImage: "arrow.down.doc")
                    }
                    if let backupURL {
                        ShareLink(item: backupURL, preview: SharePreview("Adaptive RIR backup")) {
                            Label("Share backup file", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import backup…", systemImage: "arrow.up.doc")
                    }
                    if let importMessage {
                        Text(importMessage).font(.caption).foregroundStyle(.secondary)
                    }
                    if store.unreadableRecords > 0 {
                        Label("\(store.unreadableRecords) records couldn't be read", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(Theme.red)
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("A copy of every plan and workout is written automatically after each save. Importing adds anything missing and never overwrites what's here.")
                }

                if SupabaseClient.shared.isConfigured {
                    accountSection
                }

                Section {
                    LabeledContent("Workouts logged", value: "\(store.logs.count)")
                    LabeledContent("Custom exercises", value: "\(store.customExercises.count)")
                    if let plan = store.activePlan {
                        LabeledContent("Active plan", value: plan.name)
                    }
                    if let exportURL {
                        ShareLink(item: exportURL, preview: SharePreview("Adaptive RIR workouts")) {
                            Label("Export workouts (CSV)", systemImage: "square.and.arrow.up")
                        }
                        .disabled(store.logs.isEmpty)
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("Everything stays on this device. The export is one row per set.")
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    Link("Privacy Policy", destination: AppLinks.privacyPolicy)
                    Link("Support", destination: AppLinks.support)
                }
            }
            .tabBarInset()
            .navigationTitle("Profile")
            .onChange(of: weightUnitRaw) { oldRaw, newRaw in
                guard let old = WeightUnit(rawValue: oldRaw), let new = WeightUnit(rawValue: newRaw) else { return }
                store.unitDidChange(from: old, to: new)
                barWeight = 0
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    if let added = store.importBackup(from: url) {
                        importMessage = "Added \(added.plans) plans, \(added.logs) workouts, \(added.exercises) exercises."
                    }
                case .failure(let error):
                    importMessage = error.localizedDescription
                }
            }
            .task(id: store.logs.count) {
                exportURL = WorkoutExport.writeTemporaryFile(logs: store.logs, unit: unit)
            }
        }
    }

    private var unit: WeightUnit { WeightUnit(rawValue: weightUnitRaw) ?? .kg }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    // MARK: - Account

    private var accountSection: some View {
        Section {
            if isSignedIn {
                LabeledContent("Status", value: "Signed in")
                if let last = sync.lastSyncedAt {
                    LabeledContent("Last synced", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                Button {
                    Task { await sync.syncNow(store: store) }
                } label: {
                    HStack {
                        Text(sync.isSyncing ? "Syncing…" : "Sync now")
                        if sync.isSyncing { Spacer(); ProgressView() }
                    }
                }
                .disabled(sync.isSyncing)
                if let error = sync.lastError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Button("Sign out") {
                    SupabaseClient.shared.signOut()
                    isSignedIn = false
                }
                Button("Delete account", role: .destructive) { showDeleteAccount = true }
                    .confirmationDialog("Delete your account and all cloud data?", isPresented: $showDeleteAccount, titleVisibility: .visible) {
                        Button("Delete account", role: .destructive) { deleteAccount() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Workouts stay on this device. Cloud copies and your login are removed permanently.")
                    }
            } else {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                HStack {
                    Button("Sign in") { authenticate(signUp: false) }
                    Spacer()
                    Button("Create account") { authenticate(signUp: true) }
                }
                .disabled(authBusy || email.isEmpty || password.isEmpty)
                if authBusy { ProgressView() }
                if let message = authMessage {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Cloud backup")
        } footer: {
            Text("Optional. Your training data lives on this device; an account backs it up and syncs it between your devices.")
        }
    }

    private func authenticate(signUp: Bool) {
        authBusy = true
        authMessage = nil
        Task {
            do {
                if signUp { try await SupabaseClient.shared.signUp(email: email, password: password) }
                try await SupabaseClient.shared.signIn(email: email, password: password)
                isSignedIn = true
                password = ""
                await sync.syncNow(store: store)
            } catch {
                authMessage = error.localizedDescription
            }
            authBusy = false
        }
    }

    private func deleteAccount() {
        authBusy = true
        Task {
            do {
                try await SupabaseClient.shared.deleteAccount()
                isSignedIn = false
            } catch {
                authMessage = error.localizedDescription
            }
            authBusy = false
        }
    }
}
