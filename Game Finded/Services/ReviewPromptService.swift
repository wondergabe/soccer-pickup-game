//
//  ReviewPromptService.swift
//  Game Finded
//
//  Presents the system App Store rating sheet and persists a device-local
//  "already asked" flag so the ask happens at most once. StoreKit decides
//  whether the sheet actually appears.
//

import Foundation
import StoreKit
import UIKit

struct ReviewPromptService: ReviewPromptServicing {
    private static let requestedKey = "review.prompt.requested"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasRequestedReview: Bool {
        defaults.bool(forKey: Self.requestedKey)
    }

    func requestReview() {
        // Mark before presenting: even if StoreKit quietly declines to show
        // the sheet, we don't re-ask on every feed refresh.
        defaults.set(true, forKey: Self.requestedKey)
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        AppStore.requestReview(in: scene)
    }
}
