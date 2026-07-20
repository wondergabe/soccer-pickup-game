//
//  ReviewPromptPolicy.swift
//  Game Finded
//
//  Pure eligibility rule for the one-time App Store rating ask. The ask is
//  earned by showing up: only after the player's second completed game (the
//  server-maintained tenure count), so a fresh install never sees it.
//

import Foundation

enum ReviewPromptPolicy {
    /// Completed games a player needs before we ask for a rating.
    static let gamesRequired = 2

    /// Whether to ask now. At most one ask, ever — StoreKit throttles on its
    /// own, but a rating request should stay rare and feel earned.
    static func shouldRequest(gamesPlayed: Int, hasAlreadyRequested: Bool) -> Bool {
        gamesPlayed >= gamesRequired && !hasAlreadyRequested
    }
}
