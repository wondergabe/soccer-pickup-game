//
//  NotificationService.swift
//  Game Finded
//
//  Schedules/cancels a per-game local reminder. Wraps UNUserNotificationCenter
//  behind a protocol so callers are testable. Local notifications need no
//  Info.plist usage string.
//

import Foundation
import UIKit
import UserNotifications

protocol NotificationScheduling {
    /// Asks for alert/sound permission; returns whether it's granted.
    func requestAuthorization() async -> Bool
    /// Schedules a one-off reminder at `date`, identified by `id` (idempotent per id).
    /// `matchId` rides in the payload so a tap can route to the game.
    func scheduleGameReminder(id: String, title: String, body: String, at date: Date, matchId: UUID) async
    /// Cancels a previously scheduled reminder.
    func cancelGameReminder(id: String)
}

struct NotificationService: NotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func requestAuthorization() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { await Self.registerWithAPNsIfAuthorized() }
        return granted
    }

    /// Refreshes the APNs token on every authorized launch. This does not show a
    /// permission prompt; first-time permission remains tied to the onboarding ask.
    static func registerWithAPNsIfAuthorized() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            await MainActor.run {
                UIApplication.shared.registerForRemoteNotifications()
            }
        default:
            break
        }
    }

    func scheduleGameReminder(id: String, title: String, body: String, at date: Date, matchId: UUID) async {
        guard date > Date() else { return }
        guard await requestAuthorization() else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // Carry the match id so a tap routes through the deep-link router.
        content.userInfo = ["match_id": matchId.uuidString]

        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await center.add(request)
    }

    func cancelGameReminder(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }
}
