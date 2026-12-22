//
//  RestNotifier.swift
//  AdaptiveRIR
//
//  One local notification when the rest timer ends while the app is in the
//  background. Permission is requested the first time a set is completed
//  with alerts on; nothing is scheduled if it's refused.
//
//  Removing a notification is a synchronous call to the system's notification
//  service. When that service is slow to answer, the caller waits, so none of
//  these calls run on the main thread: they used to, and tapping "Finish
//  workout" could freeze the app.
//

import Foundation
import UserNotifications

/// The parts of the notification service the rest timer uses. `remove` and
/// `add` may block; `RestNotifier` calls them from its own queue.
nonisolated protocol RestAlertService: Sendable {
    func requestPermission() async -> Bool
    func remove()
    func add(endingAt date: Date, exercise: String)
}

@MainActor
final class RestNotifier {
    static let shared = RestNotifier(service: SystemRestAlerts())

    private let service: any RestAlertService
    /// Serial, so removals and additions reach the service in the order they were asked for.
    private let queue = DispatchQueue(label: "rest-notifier", qos: .userInitiated)
    /// Identifies the latest request. A schedule still waiting for permission
    /// gives up when it's no longer the latest: the rest ended, or the workout did.
    private var latest = 0

    init(service: any RestAlertService) {
        self.service = service
    }

    @discardableResult
    func schedule(endingAt date: Date, exercise: String) -> Task<Void, Never> {
        latest += 1
        let request = latest
        return Task {
            guard await service.requestPermission(), request == latest else { return }
            queue.async { [service] in
                service.remove()
                service.add(endingAt: date, exercise: exercise)
            }
        }
    }

    func cancel() {
        latest += 1
        queue.async { [service] in service.remove() }
    }

    /// Returns once everything queued so far has reached the service.
    func drain() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }
}

nonisolated struct SystemRestAlerts: RestAlertService {
    private static let identifier = "rest-timer"

    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        return await center.notificationSettings().authorizationStatus == .authorized
    }

    func remove() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
    }

    func add(endingAt date: Date, exercise: String) {
        let content = UNMutableNotificationContent()
        content.title = "Rest done"
        content.body = "Next set of \(exercise)."
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
