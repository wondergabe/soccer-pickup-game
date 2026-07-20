//
//  ReviewPromptServicing.swift
//  Game Finded
//
//  Contract for the one-time App Store rating ask.
//

import Foundation

protocol ReviewPromptServicing {
    /// Whether this device has ever made the rating ask.
    var hasRequestedReview: Bool { get }
    /// Asks StoreKit for the rating sheet and remembers that we asked.
    func requestReview()
}
