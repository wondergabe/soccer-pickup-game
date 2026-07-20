//
//  HostReputation.swift
//  Game Finded
//
//  Pure, view-agnostic host trust badges in the MatchGuidance / Tenure style. These
//  build a first-timer's confidence right before they pay, and deliberately reward
//  RELIABILITY + EXPERIENCE only — games hosted and host rating — never a skill
//  signal. Input-driven so new trust sources (e.g. "run 6 weeks straight") can be
//  added as more badges without touching the views.
//

import Foundation

enum HostReputation {

    struct Badge: Identifiable, Hashable {
        let systemImage: String
        let text: String
        /// Whether this badge is the star rating (views tint it distinctly).
        var isRating: Bool = false
        var id: String { systemImage + text }
    }

    /// Trust badges for a host, ordered experience → rating. Falls back to a warm
    /// "New host" when there's nothing to show yet (never a cold blank).
    static func badges(hostedGames: Int?, rating: Double?, ratingCount: Int) -> [Badge] {
        var out: [Badge] = []

        if let hosted = hostedGames, hosted > 0 {
            out.append(Badge(systemImage: "sportscourt.fill",
                             text: "Hosted \(hosted) game\(hosted == 1 ? "" : "s")"))
        }
        if ratingCount > 0, let rating {
            out.append(Badge(systemImage: "star.fill",
                             text: "\(formatRating(rating))★ (\(ratingCount))",
                             isRating: true))
        }
        if out.isEmpty {
            out.append(Badge(systemImage: "sparkles", text: "New host"))
        }
        return out
    }

    /// One-line summary, e.g. "Hosted 20 games · 4.8★ (12)" or "New host".
    static func summary(hostedGames: Int?, rating: Double?, ratingCount: Int) -> String {
        badges(hostedGames: hostedGames, rating: rating, ratingCount: ratingCount)
            .map(\.text)
            .joined(separator: " · ")
    }

    /// One decimal place, e.g. 4.75 → "4.8", 5 → "5.0".
    static func formatRating(_ rating: Double) -> String {
        String(format: "%.1f", rating)
    }
}
