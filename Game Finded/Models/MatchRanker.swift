//
//  MatchRanker.swift
//  Game Finded
//
//  Pure, stateless relevance scoring for the games feed — the same view-agnostic,
//  unit-testable spirit as MatchGuidance. Given what we know about the player
//  (where they are, what they favorite, their saved prefs, the position they play)
//  it ranks OPEN games so the most joinable, nearby, timely ones float up.
//
//  Design rules baked in here:
//   • It never matches on the player's *skill* — there is no skill input. Instead it
//     rewards accessibility: "All levels" games rank above vibe-restricted ones for
//     everyone, so a beginner and an ex-pro see the same openness signal.
//   • Nothing is hidden. Full / waitlist-only games are ranked *down*, never dropped.
//   • Missing signals are neutral, not penalties (e.g. unknown distance).
//

import Foundation
import CoreLocation

enum MatchRanker {

    // MARK: - Weights (the whole tuning surface in one place)

    /// Each factor contributes `weight × factor`, where `factor` is normalized to
    /// roughly [0, 1] (urgency dips negative for full games). Bigger weight = louder.
    enum Weight {
        /// Proximity — the single biggest lever once we know where the player is.
        static let distance = 30.0
        /// Favoriting a facility is a strong, explicit signal of intent.
        static let favorite = 25.0
        /// "All levels" openness — surfaced above restricted games for everyone.
        static let accessibility = 20.0
        /// The almost-full "get in before it's gone" nudge.
        static let urgency = 15.0
        /// Soon-but-not-too-soon timing.
        static let timing = 12.0
        /// Prefs: the game falls on a preferred weekday.
        static let preferredDay = 8.0
        /// Prefs: the game falls in a preferred time-of-day bucket.
        static let preferredTime = 8.0
        /// Small nudge toward games that still need a keeper, for keepers.
        static let goalkeeperNeed = 6.0
    }

    // MARK: - Tuning constants

    /// Distance at/*beyond* which the proximity factor bottoms out at 0.
    static let maxDistanceMiles = 25.0
    /// The proximity factor used when we can't measure distance — neutral, so a
    /// missing location neither helps nor hurts a game relative to its peers.
    static let neutralDistanceScore = 0.5
    /// The (negative) urgency factor for a full, waitlist-only game — ranked down.
    static let fullGameUrgency = -1.0
    private static let metersPerMile = 1609.344

    // MARK: - Score

    /// A single relevance score for `match`. Higher is more relevant. Pure: the same
    /// inputs always yield the same number. `now`/`calendar` are injectable so the
    /// time-based factors are deterministic under test.
    static func score(
        match: Match,
        playerPosition: String?,
        playerLocation: CLLocationCoordinate2D?,
        favoriteFacilityIds: Set<UUID>,
        prefs: PlayerPrefs,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Double {
        var total = 0.0

        total += Weight.distance * proximityFactor(for: match, playerLocation: playerLocation)
        total += Weight.accessibility * accessibilityFactor(for: match)
        total += Weight.urgency * urgencyFactor(for: match)
        total += Weight.favorite * favoriteFactor(for: match, favoriteFacilityIds: favoriteFacilityIds)
        total += Weight.goalkeeperNeed * goalkeeperFactor(for: match, playerPosition: playerPosition)

        // Time-based factors need a kickoff.
        if let start = match.slot?.startTime {
            let weekday = calendar.component(.weekday, from: start) - 1   // 0 = Sunday
            if !prefs.preferredDays.isEmpty, prefs.preferredDays.contains(weekday) {
                total += Weight.preferredDay
            }
            if !prefs.preferredTimesOfDay.isEmpty,
               prefs.preferredTimesOfDay.contains(timeOfDay(for: start, calendar: calendar)) {
                total += Weight.preferredTime
            }
            let daysUntil = start.timeIntervalSince(now) / 86_400
            total += Weight.timing * timelinessFactor(daysUntil: daysUntil)
        }

        return total
    }

    // MARK: - Up next

    /// The player's next confirmed game — the soonest game they've confirmed that
    /// hasn't ended yet (so an in-progress game still counts). Nil if none / no user.
    static func upNext(from matches: [Match], userId: UUID?, now: Date = Date()) -> Match? {
        guard userId != nil else { return nil }
        return matches
            .filter { $0.isConfirmed(by: userId) && ($0.slot?.endTime ?? .distantPast) > now }
            .min { ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture) }
    }

    // MARK: - Factors (each ~[0, 1], urgency can go to fullGameUrgency)

    /// 1 when the player is on top of the facility, decaying linearly to 0 at
    /// `maxDistanceMiles`. Neutral when either coordinate is unknown.
    static func proximityFactor(for match: Match, playerLocation: CLLocationCoordinate2D?) -> Double {
        guard let playerLocation,
              let lat = match.slot?.facility?.latitude,
              let lon = match.slot?.facility?.longitude else {
            return neutralDistanceScore
        }
        let from = CLLocation(latitude: playerLocation.latitude, longitude: playerLocation.longitude)
        let to = CLLocation(latitude: lat, longitude: lon)
        let miles = from.distance(from: to) / metersPerMile
        return max(0, 1 - miles / maxDistanceMiles)
    }

    /// 1 for "All levels" games, 0 for skill/vibe-restricted ones. Deliberately a
    /// property of the *game*, not the player — we never match on player skill.
    static func accessibilityFactor(for match: Match) -> Double {
        match.skillLevel == "all" ? 1 : 0
    }

    /// Rewards the almost-full sweet spot: 0 wide-open → ~1 nearly-full, following
    /// the confirmed fill ratio. A full (waitlist-only) game drops to a negative
    /// factor so it sinks below open games without being removed.
    static func urgencyFactor(for match: Match) -> Double {
        guard match.playerCap > 0 else { return 0 }
        if match.isFull { return fullGameUrgency }
        return Double(match.joinedCount) / Double(match.playerCap)
    }

    /// 1 when this game's facility is one the player favorited, else 0.
    static func favoriteFactor(for match: Match, favoriteFacilityIds: Set<UUID>) -> Double {
        guard let facilityId = match.slot?.facilityId else { return 0 }
        return favoriteFacilityIds.contains(facilityId) ? 1 : 0
    }

    /// 1 for a keeper looking at a game that still has no confirmed keeper, else 0.
    static func goalkeeperFactor(for match: Match, playerPosition: String?) -> Double {
        guard isKeeper(playerPosition) else { return 0 }
        let alreadyHasKeeper = match.confirmed.contains { isKeeper($0.position) }
        return alreadyHasKeeper ? 0 : 1
    }

    /// Soon-but-not-too-soon: peaks across the next 1–3 days, eases off for
    /// too-soon (< 1 day, hard to plan around) and fades toward two-plus weeks out.
    /// Past games score 0.
    static func timelinessFactor(daysUntil: Double) -> Double {
        switch daysUntil {
        case ..<0:      return 0
        case 0..<1:     return 0.5 + 0.5 * daysUntil          // 0.5 (now) → 1.0 (1 day)
        case 1...3:     return 1.0                            // the sweet spot
        case 3...14:    return 1.0 - 0.8 * (daysUntil - 3) / 11  // 1.0 (3d) → 0.2 (14d)
        default:        return 0.1                            // far out, still visible
        }
    }

    // MARK: - Helpers

    /// The time-of-day bucket a kickoff falls in, matching PlayerPrefs' vocabulary.
    static func timeOfDay(for date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12:  return "morning"
        case 12..<17: return "afternoon"
        default:      return "evening"
        }
    }

    /// Treats both roster vocabularies as "keeper" (the app has used "gk" and
    /// "goalkeeper" in different places).
    private static func isKeeper(_ position: String?) -> Bool {
        position == "gk" || position == "goalkeeper"
    }
}
