//
//  ReviewPromptService.swift
//  Game Finded
//
//  Presents the system App Store rating sheet. StoreKit owns durable frequency
//  control; this service only suppresses repeats within the current app process.
//

import Foundation
import StoreKit
import UIKit

struct ReviewPromptService: ReviewPromptServicing {
    private static var requestedThisSession = false

    var hasRequestedReview: Bool {
        Self.requestedThisSession
    }

    func requestReview() {
        // Mark before presenting: even if StoreKit quietly declines to show
        // the sheet, we don't re-ask on every feed refresh.
        Self.requestedThisSession = true
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        AppStore.requestReview(in: scene)
    }
}
