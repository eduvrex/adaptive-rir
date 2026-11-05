//
//  RootView.swift
//  AdaptiveRIR
//

import SwiftUI

enum AppTab: String, Hashable {
    case today, plan, trends, profile
}

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("appAppearance") private var appearanceRaw = AppAppearance.dark.rawValue
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @State private var selectedTab: AppTab = .today
    @State private var showActiveWorkout = false
    @State private var showPlanBuilder = false

    private var showsOnboarding: Bool {
        !hasOnboarded && store.activePlan == nil && store.logs.isEmpty
    }

    var body: some View {
        Group {
            if showsOnboarding {
                OnboardingView()
            } else {
                tabs
            }
        }
        .preferredColorScheme(AppAppearance(rawValue: appearanceRaw)?.colorScheme)
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private var tabs: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .today: TodayView(selectedTab: $selectedTab)
                case .plan: PlanView()
                case .trends: TrendsView()
                case .profile: ProfileView()
                }
            }

            FloatingTabBar(selection: $selectedTab, isLive: store.activeSession != nil, onStart: startAction)
        }
        .ignoresSafeArea(.keyboard)
        .fullScreenCover(isPresented: $showActiveWorkout) {
            ActiveWorkoutScreen().environmentObject(store)
        }
        .sheet(isPresented: $showPlanBuilder) {
            PlanBuilderView().environmentObject(store)
        }
    }

    /// Centre action: resume a live session, start the next planned day, or
    /// build a plan if there is none.
    private func startAction() {
        if store.activeSession != nil {
            showActiveWorkout = true
        } else if let plan = store.activePlan, !plan.isCompleted, let day = plan.suggestedDay(), let rx = store.prescription(for: day) {
            store.startWorkout(from: rx)
            showActiveWorkout = true
        } else if store.activePlan != nil {
            selectedTab = .plan
        } else {
            showPlanBuilder = true
        }
    }
}
