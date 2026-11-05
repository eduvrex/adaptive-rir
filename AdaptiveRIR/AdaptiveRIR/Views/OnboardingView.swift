//
//  OnboardingView.swift
//  AdaptiveRIR
//
//  First launch: what the app does, then straight into building a plan.
//

import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @AppStorage("weightUnit") private var weightUnitRaw = WeightUnit.kg.rawValue

    @State private var page = 0
    @State private var showBuilder = false

    private let pages: [(icon: String, title: String, body: String)] = [
        ("bolt.fill", "Lift. Rate your last set. The plan adjusts.",
         "Adaptive RIR runs a 21-week strength block for the squat, bench, deadlift and overhead press. Every working weight is a percentage of your training max."),
        ("slider.horizontal.3", "Auto-regulated, not guessed.",
         "After each session you log the reps in reserve on your final set. More in the tank than planned? The max nudges up. Fell short? It eases off. No spreadsheets."),
        ("calendar", "Built around your week.",
         "Pick the lifts you train and the days you have. Variations and accessories fill in around them, and you can swap any of them."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 20) {
                        Spacer()
                        Image(systemName: item.icon)
                            .font(.system(size: 56, weight: .bold))
                            .foregroundStyle(Theme.orange)
                        Text(item.title)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        Text(item.body)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(.horizontal, 28)
                    .frame(maxWidth: Theme.maxContentWidth)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            VStack(spacing: 12) {
                if page == pages.count - 1 {
                    Picker("Units", selection: $weightUnitRaw) {
                        ForEach(WeightUnit.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)
                }

                Button {
                    if page < pages.count - 1 {
                        withAnimation { page += 1 }
                    } else {
                        showBuilder = true
                    }
                } label: {
                    Text(page < pages.count - 1 ? "Next" : "Build my plan")
                }
                .primaryButton()
                .accessibilityIdentifier("onboardingNext")

                Button("Skip for now") { hasOnboarded = true }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: Theme.maxContentWidth)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.screen)
        .sheet(isPresented: $showBuilder) {
            PlanBuilderView(onCreated: { hasOnboarded = true })
                .environmentObject(store)
                .interactiveDismissDisabled()
        }
    }
}
