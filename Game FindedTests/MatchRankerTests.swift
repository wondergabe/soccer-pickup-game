//
//  MatchRankerTests.swift
//  Game FindedTests
//
//  Unit tests for the pure feed scorer: each factor exercised in isolation (vary one
//  input, hold the rest neutral) plus two combined ordering cases and up-next.
//

import Testing
import Foundation
import CoreLocation
@testable import Game_Finded

struct MatchRankerTests {

    // A fixed instant so the time-based factors are deterministic.
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    // Neutral defaults: no location, no favorites, empty prefs, no position.
    private let noPrefs = PlayerPrefs()

    private func score(
        _ match: Match,
        position: PlayerPosition? = nil,
        location: CLLocationCoordinate2D? = nil,
        favorites: Set<UUID> = [],
        prefs: PlayerPrefs? = nil
    ) -> Double {
        MatchRanker.score(
            match: match,
            playerPosition: position,
            playerLocation: location,
            favoriteFacilityIds: favorites,
            prefs: prefs ?? noPrefs,
            now: Self.now
        )
    }

    /// Builds a Match with only the knobs the ranker cares about.
    private func makeMatch(
        id: UUID = UUID(),
        skill: String = "all",
        cap: Int = 12,
        confirmed: Int = 0,
        confirmedKeeper: Bool = false,
        startInHours: Double = 48,
        latitude: Double? = nil,
        longitude: Double? = nil,
        facilityId: UUID = UUID(),
        confirmedUser: UUID? = nil
    ) -> Match {
        let start = Self.now.addingTimeInterval(startInHours * 3600)
        let facility = Facility(
            id: facilityId, name: "Facility", address: nil, city: nil,
            latitude: latitude, longitude: longitude, contactPhone: nil, photoURL: nil,
            status: .active, entrancePhotoURL: nil, gateCode: nil,
            parkingLatitude: nil, parkingLongitude: nil, parkingNote: nil
        )
        let slot = Slot(
            id: UUID(), facilityId: facilityId, startTime: start,
            endTime: start.addingTimeInterval(5400), fieldSize: "6v6",
            basePrice: 0, status: "open", facility: facility
        )
        var roster: [RosterEntry] = []
        for i in 0..<confirmed {
            let keeper = confirmedKeeper && i == 0
            roster.append(RosterEntry(playerId: UUID(), status: "confirmed",
                                      createdAt: Self.now,
                                      position: keeper ? .goalkeeper : .midfield,
                                      note: nil,
                                      paymentDeadline: nil))
        }
        if let confirmedUser {
            roster.append(RosterEntry(playerId: confirmedUser, status: "confirmed",
                                      createdAt: Self.now, position: .midfield, note: nil, paymentDeadline: nil))
        }
        return Match(id: id, slotId: slot.id, hostId: UUID(), skillLevel: skill,
                     genderMix: "coed", playerCap: cap, minPlayers: 0, description: nil,
                     status: "open", slot: slot, reservations: roster)
    }

    // MARK: - Distance

    @Test func distance_closerScoresHigher() {
        let player = CLLocationCoordinate2D(latitude: 39.7, longitude: -104.9)
        let near = makeMatch(latitude: 39.71, longitude: -104.91)
        let far = makeMatch(latitude: 40.6, longitude: -105.9)
        #expect(score(near, location: player) > score(far, location: player))
    }

    @Test func distance_neutralWhenLocationNil() {
        // With no player location, two games at different coordinates tie on distance
        // (everything else here is identical), so the scores match exactly.
        let near = makeMatch(latitude: 39.71, longitude: -104.91)
        let far = makeMatch(latitude: 40.6, longitude: -105.9)
        #expect(score(near) == score(far))
    }

    // MARK: - Accessibility (never player skill)

    @Test func accessibility_allLevelsOutranksRestricted() {
        let open = makeMatch(skill: "all")
        let restricted = makeMatch(skill: "advanced")
        #expect(score(open) > score(restricted))
    }

    @Test func accessibility_beginnerAndAdvancedGamesScoreEquallyRestricted() {
        // Neither is "all" → both get 0 accessibility; the factor doesn't read player
        // skill (there is none), so restricted games are equal regardless of level.
        #expect(score(makeMatch(skill: "beginner")) == score(makeMatch(skill: "advanced")))
    }

    // MARK: - Urgency

    @Test func urgency_almostFull_beatsWideOpen_beatsFull() {
        let almostFull = makeMatch(cap: 12, confirmed: 11)
        let wideOpen = makeMatch(cap: 12, confirmed: 0)
        let full = makeMatch(cap: 12, confirmed: 12)

        #expect(score(almostFull) > score(wideOpen))
        #expect(score(wideOpen) > score(full))
    }

    @Test func urgency_fullGameStillScoresFinite_notHidden() {
        let full = makeMatch(cap: 12, confirmed: 12)
        #expect(score(full).isFinite)   // ranked down, never dropped
    }

    // MARK: - Favorite facility

    @Test func favorite_boostsFavoritedFacility() {
        let favId = UUID()
        let favorited = makeMatch(facilityId: favId)
        let other = makeMatch(facilityId: UUID())
        #expect(score(favorited, favorites: [favId]) > score(other, favorites: [favId]))
    }

    // MARK: - Preferred day / time

    @Test func preferredDay_boostsMatchingWeekday() {
        let match = makeMatch(startInHours: 48)
        let start = match.slot!.startTime
        let weekday = Calendar.current.component(.weekday, from: start) - 1
        let hit = score(match, prefs: PlayerPrefs(preferredDays: [weekday]))
        let miss = score(match, prefs: PlayerPrefs(preferredDays: []))
        #expect(hit > miss)
    }

    @Test func preferredTime_boostsMatchingBucket() {
        let match = makeMatch(startInHours: 48)
        let bucket = MatchRanker.timeOfDay(for: match.slot!.startTime)
        let hit = score(match, prefs: PlayerPrefs(preferredTimesOfDay: [bucket]))
        let miss = score(match, prefs: PlayerPrefs(preferredTimesOfDay: []))
        #expect(hit > miss)
    }

    // MARK: - Timing (soon but not too soon)

    @Test func timing_oneToThreeDays_beatsTooSoonAndFarOut() {
        let sweetSpot = makeMatch(startInHours: 48)      // 2 days
        let tooSoon = makeMatch(startInHours: 2)         // 2 hours
        let farOut = makeMatch(startInHours: 24 * 20)    // 20 days

        #expect(score(sweetSpot) > score(tooSoon))
        #expect(score(sweetSpot) > score(farOut))
    }

    // MARK: - Goalkeeper need

    @Test func goalkeeper_boostForKeeperWhenGameNeedsOne() {
        let needsKeeper = makeMatch(confirmed: 3, confirmedKeeper: false)
        #expect(score(needsKeeper, position: .goalkeeper) > score(needsKeeper, position: .midfield))
    }

    @Test func goalkeeper_noBoostWhenGameAlreadyHasKeeper() {
        let hasKeeper = makeMatch(confirmed: 3, confirmedKeeper: true)
        #expect(score(hasKeeper, position: .goalkeeper) == score(hasKeeper, position: .midfield))
    }

    // MARK: - Combined ordering

    @Test func combined_strongMatchSortsAboveWeakMatch() {
        let player = CLLocationCoordinate2D(latitude: 39.7, longitude: -104.9)
        let favId = UUID()

        // Near, favorited, all-levels, almost full, 2 days out.
        let strong = makeMatch(skill: "all", cap: 12, confirmed: 10, startInHours: 48,
                               latitude: 39.71, longitude: -104.91, facilityId: favId)
        // Far, not favorited, restricted, wide open, 3 weeks out.
        let weak = makeMatch(skill: "advanced", cap: 12, confirmed: 0, startInHours: 24 * 21,
                             latitude: 41.2, longitude: -106.4, facilityId: UUID())

        let ranked = [weak, strong].sorted {
            score($0, location: player, favorites: [favId]) > score($1, location: player, favorites: [favId])
        }
        #expect(ranked.first?.id == strong.id)
    }

    @Test func combined_prefsAndKeeperTipTheOrder() {
        // Two otherwise-similar all-levels games; prefs + a keeper opening tip m1 up.
        let keeper = PlayerPosition.goalkeeper
        let m1 = makeMatch(skill: "all", cap: 12, confirmed: 4, confirmedKeeper: false, startInHours: 48)
        let m2 = makeMatch(skill: "all", cap: 12, confirmed: 4, confirmedKeeper: true, startInHours: 24 * 10)

        let weekday = Calendar.current.component(.weekday, from: m1.slot!.startTime) - 1
        let bucket = MatchRanker.timeOfDay(for: m1.slot!.startTime)
        let prefs = PlayerPrefs(preferredDays: [weekday], preferredTimesOfDay: [bucket])

        let ranked = [m2, m1].sorted {
            score($0, position: keeper, prefs: prefs) > score($1, position: keeper, prefs: prefs)
        }
        #expect(ranked.first?.id == m1.id)
    }

    // MARK: - Up next

    @Test func upNext_returnsSoonestConfirmedUnfinishedGame() {
        let me = UUID()
        let soon = makeMatch(startInHours: 24, confirmedUser: me)
        let later = makeMatch(startInHours: 72, confirmedUser: me)
        let notMine = makeMatch(startInHours: 1)   // no confirmed reservation for me

        let result = MatchRanker.upNext(from: [later, notMine, soon], userId: me, now: Self.now)
        #expect(result?.id == soon.id)
    }

    @Test func upNext_ignoresPastAndUnconfirmed() {
        let me = UUID()
        let past = makeMatch(startInHours: -48, confirmedUser: me)   // already over
        let future = makeMatch(startInHours: 96, confirmedUser: me)

        #expect(MatchRanker.upNext(from: [past, future], userId: me, now: Self.now)?.id == future.id)
        #expect(MatchRanker.upNext(from: [past], userId: me, now: Self.now) == nil)
        #expect(MatchRanker.upNext(from: [future], userId: nil, now: Self.now) == nil)
    }
}
