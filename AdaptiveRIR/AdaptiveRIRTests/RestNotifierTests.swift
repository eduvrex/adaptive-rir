//
//  RestNotifierTests.swift
//  AdaptiveRIRTests
//
//  The notification service can be slow to answer. The rest timer must never
//  make the screen wait for it, and must not schedule an alert after the rest
//  or the workout has ended.
//

import Foundation
import Testing
@testable import AdaptiveRIR

/// Records calls in order. `remove` can be held to imitate a service that doesn't answer.
private final class FakeAlerts: RestAlertService, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    private let hold: DispatchSemaphore?
    private let permission: @Sendable () async -> Bool

    init(hold: DispatchSemaphore? = nil, permission: @escaping @Sendable () async -> Bool = { true }) {
        self.hold = hold
        self.permission = permission
    }

    var calls: [String] { lock.withLock { recorded } }
    func requestPermission() async -> Bool { await permission() }
    func remove() {
        _ = hold?.wait(timeout: .now() + 5)
        lock.withLock { recorded.append("remove") }
    }
    func add(endingAt date: Date, exercise: String) { lock.withLock { recorded.append("add \(exercise)") } }
}

@MainActor
struct RestNotifierTests {
    private let end = Date(timeIntervalSinceNow: 120)

    @Test func cancelDoesNotWaitForAServiceThatHangs() async {
        let hold = DispatchSemaphore(value: 0)
        let alerts = FakeAlerts(hold: hold)
        let notifier = RestNotifier(service: alerts)

        notifier.cancel()
        #expect(alerts.calls.isEmpty, "cancel() waited for the service to answer")

        hold.signal()
        await notifier.drain()
        #expect(alerts.calls == ["remove"])
    }

    @Test func aNewRestReplacesTheOldOneAndCancelClearsIt() async {
        let alerts = FakeAlerts()
        let notifier = RestNotifier(service: alerts)

        await notifier.schedule(endingAt: end, exercise: "Squat").value
        await notifier.schedule(endingAt: end, exercise: "Bench").value
        notifier.cancel()
        await notifier.drain()
        #expect(alerts.calls == ["remove", "add Squat", "remove", "add Bench", "remove"])
    }

    @Test func finishingWhilePermissionIsPendingSchedulesNothing() async {
        let (answer, tap) = AsyncStream.makeStream(of: Bool.self)
        let alerts = FakeAlerts(permission: { for await allowed in answer { return allowed }; return false })
        let notifier = RestNotifier(service: alerts)

        let pending = notifier.schedule(endingAt: end, exercise: "Squat")
        notifier.cancel()
        tap.yield(true)
        await pending.value
        await notifier.drain()
        #expect(alerts.calls == ["remove"])
    }

    @Test func refusedPermissionSchedulesNothing() async {
        let alerts = FakeAlerts(permission: { false })
        let notifier = RestNotifier(service: alerts)

        await notifier.schedule(endingAt: end, exercise: "Squat").value
        await notifier.drain()
        #expect(alerts.calls.isEmpty)
    }
}
