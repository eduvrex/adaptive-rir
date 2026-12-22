//
//  StoreEdgeCaseTests.swift
//  AdaptiveRIRTests
//
//  The store at its edges: partial sessions, light lifts, unit switches.
//

import Foundation
import SwiftData
import Testing
@testable import AdaptiveRIR

extension AppStoreTests {

    @Test func aPartialSessionOnlyMovesTheLiftsItTrained() throws {
        let store = try makeStore()
        store.activatePlan(makePlan())
        let squatDay = store.activePlan!.days.first { $0.slots.contains { $0.exerciseID == "back-squat" } }!
        store.startWorkout(from: try #require(store.prescription(for: squatDay)))

        // Three of the five squat sets, nothing else.
        var session = store.activeSession!
        let squat = session.log.entries.firstIndex { $0.exerciseID == "back-squat" }!
        for set in 0..<3 { session.log.entries[squat].sets[set].isCompleted = true }
        store.updateActiveSession(session)

        let before = store.activePlan!.state.trainingMaxes
        let summary = try #require(store.finishActiveSession())
        let after = store.activePlan!.state.trainingMaxes

        #expect(abs(after["back-squat"]! - before["back-squat"]! * 0.95) < 1e-9)       // 2 sets short → −5 %
        for (id, value) in before where id != "back-squat" { #expect(after[id] == value, "\(id)") }
        #expect(summary.maxChanges.map(\.id) == ["back-squat"])
        #expect(abs((summary.maxChanges.first?.percent ?? 0) + 5) < 1e-9)
        #expect(store.logs.first?.totalCompletedSets == 3)
        #expect(store.activePlan?.state.completedDayIDsThisWeek == [squatDay.id])
    }
}
