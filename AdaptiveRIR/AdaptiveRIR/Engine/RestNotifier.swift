//
//  RestNotifier.swift
//  AdaptiveRIR
//
//  One local notification when the rest timer ends while the app is in the
//  background. Permission is requested the first time a set is completed
//  with alerts on; nothing is scheduled if it's refused.
//

import Foundation
import UserNotifications

enum RestNotifier {
    static let identifier = "rest-timer"

    static func schedule(endingAt date: Date, exercise: String) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "Rest done"
        content.body = "Next set of \(exercise)."
        content.sound = .default
        content.interruptionLevel = .timeSensitive

        let seconds = max(1, date.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
