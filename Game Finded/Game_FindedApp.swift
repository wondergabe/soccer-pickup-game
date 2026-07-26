//
//  Game_FindedApp.swift
//  Game Finded
//
//  Created by Gabriel Ramos on 7/12/26.
//

import SwiftUI
import StripeCore
import UIKit
import UserNotifications

@main
struct Game_FindedApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var appDelegate
    // Created once for the whole app and shared through the environment so every
    // screen reads the same auth session.
    @State private var auth = AuthViewModel()
    // Deep-link / notification routing target, shared with the notification delegate.
    @State private var router = DeepLinkRouter.shared

    init() {
        // Configure Stripe once, before any PaymentSheet is presented.
        StripeAPI.defaultPublishableKey = StripeConfig.publishableKey
        // Route notification taps through the same deep-link router.
        UNUserNotificationCenter.current().delegate = NotificationTapRouter.shared
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // App Store screenshot harness: launched with `-screenshots 1`, it renders
            // real player screens seeded with offline demo data. Never reached in a
            // normal launch, and compiled out entirely of Release builds.
            if UserDefaults.standard.bool(forKey: "screenshots") {
                ScreenshotHost()
            } else {
                productionRoot
            }
            #else
            productionRoot
            #endif
        }
    }

    private var productionRoot: some View {
        ContentView()
            .environment(auth)
            .environment(router)
            // Universal Links arrive as a browsing user-activity…
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { router.openURL(url) }
            }
            // …custom-scheme (kickr://) links arrive here.
            .onOpenURL { router.openURL($0) }
            // Design is built around light surfaces; pin the scheme so the
            // app looks the same regardless of the device appearance setting.
            .preferredColorScheme(.light)
    }
}

// MARK: - APNs registration

/// Receives Apple's opaque token and immediately syncs it to the authenticated
/// Supabase account. The token is never persisted in the app bundle or UserDefaults.
final class PushAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushTokenRegistry.shared.receive(deviceToken)
        let token = PushRegistration.tokenString(from: deviceToken)
        Task {
            do {
                try await PushDeviceService().register(deviceToken: token)
            } catch {
                #if DEBUG
                print("APNs token sync deferred: \(error.localizedDescription)")
                #endif
            }
        }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("APNs registration failed: \(error.localizedDescription)")
        #endif
    }
}

// MARK: - Deep-link router

/// The single sink for "open this match" intents from Universal Links, the
/// custom scheme, and notification taps. The UI observes `pendingMatchId` and
/// presents the match; it survives the signed-out → signed-in transition so a
/// link followed while logged out lands the user on the match after auth.
@MainActor
@Observable
final class DeepLinkRouter {
    static let shared = DeepLinkRouter()

    var pendingMatchId: UUID?

    func open(_ link: DeepLink) {
        switch link {
        case .match(let id): pendingMatchId = id
        }
    }

    /// Parses a URL and routes it; ignores anything unrecognized.
    func openURL(_ url: URL) {
        if let link = DeepLink.parse(url) { open(link) }
    }

    /// Routes a notification payload carrying a `match_id`.
    func openMatch(idString: String?) {
        guard let idString, let id = UUID(uuidString: idString) else { return }
        pendingMatchId = id
    }
}

// MARK: - Notification tap routing

/// Bridges `UNUserNotificationCenter` callbacks (a global delegate) to the
/// SwiftUI `DeepLinkRouter`. A tap on a reminder/promotion notification opens its
/// match; foreground notifications still present as a banner.
final class NotificationTapRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationTapRouter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let matchId = response.notification.request.content.userInfo["match_id"] as? String
        Task { @MainActor in
            DeepLinkRouter.shared.openMatch(idString: matchId)
            completionHandler()
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
