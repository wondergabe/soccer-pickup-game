//
//  ScreenshotFixtures.swift
//  Game Finded
//
//  Curated, offline demo data for App Store screenshots. Compiled ONLY in DEBUG and
//  only reached when the app is launched with `-screenshots 1` (see ScreenshotHost).
//  It never runs in a shipping build and touches no network, auth, or Supabase.
//
//  The goal is a believable, player-centric snapshot: a live feed spread across the
//  next few days, a confirmed "up next" game with a countdown, full and filling
//  rosters, trusted hosts, and a rich stats hub — all dated relative to "now" so the
//  Today / Tomorrow headers and countdowns are always real at capture time.
//

#if DEBUG
import Foundation
import CoreLocation

/// A single, shared demo dataset built once per launch. Mock services and the host
/// view both read `DemoData.shared`, so ids line up across the feed, rosters, and stats.
struct DemoData {
    static let shared = DemoData()

    // The signed-in player these screenshots are "shot" from.
    let userId = UUID()

    let facilities: [Facility]
    let players: [UUID: PlayerProfile]
    let matches: [Match]
    let slots: [Slot]
    let profile: Profile
    let stats: [GameStat]
    let favorites: Set<UUID>

    // MARK: - Build

    init() {
        // Local date helpers (kept out of `self` so they're callable mid-init).
        func hours(_ h: Double) -> Date { Date().addingTimeInterval(h * 3600) }
        func day(_ days: Int, hour: Int, minute: Int = 0) -> Date {
            let cal = Calendar.current
            let base = cal.date(byAdding: .day, value: days, to: Date()) ?? Date()
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
        }

        // --- People (nil avatars → clean colored initials, no broken network images) ---
        let me = userId
        let marcus  = Player.make("Marcus Bell",  games: 214, hostRating: 4.9, hostRatingCount: 63, hosted: 71)
        let diego   = Player.make("Diego Torres",  games: 88,  hosted: 14)
        let priya   = Player.make("Priya Nair",    games: 6)                 // new host
        let sam     = Player.make("Sam Rivera",    games: 42)
        let aisha   = Player.make("Aisha Khan",    games: 19)
        let leo     = Player.make("Leo Park",      games: 130)
        let noah     = Player.make("Noah Fischer", games: 57)
        let mateo   = Player.make("Mateo Silva",   games: 73)
        let jonas   = Player.make("Jonas Weber",   games: 25)
        let kenji   = Player.make("Kenji Watanabe", games: 96)
        let omar    = Player.make("Omar Haddad",   games: 34)
        let theo    = Player.make("Theo Dubois",   games: 11)
        let mePlayer = PlayerProfile(id: me, displayName: "Alex Morgan", avatarURL: nil,
                                     avatarPreset: "ball", skillLevel: nil, gamesPlayed: 27)

        var playerMap: [UUID: PlayerProfile] = [:]
        for p in [mePlayer, marcus, diego, priya, sam, aisha, leo, noah, mateo, jonas, kenji, omar, theo] {
            playerMap[p.id] = p
        }
        self.players = playerMap

        // --- Facilities (clustered around Austin, TX so the map frames nicely) ---
        let yard = Facility.demo(name: "The Yard Indoor Soccer", city: "Austin",
                                 address: "1200 E 5th St, Austin, TX", lat: 30.2649, lng: -97.7229,
                                 gateCode: "1908", parking: "Free lot behind the building — enter off 5th.")
        let dome = Facility.demo(name: "Eastside Sports Dome", city: "Austin",
                                 address: "2401 Webberville Rd, Austin, TX", lat: 30.2712, lng: -97.6998)
        let zilker = Facility.demo(name: "Zilker Turf Park", city: "Austin",
                                   address: "2100 Barton Springs Rd, Austin, TX", lat: 30.2669, lng: -97.7729,
                                   gateCode: "4455", parking: "Lot A fills fast — street parking on Andrew Zilker Rd.")
        let north = Facility.demo(name: "North Loop Futsal", city: "Austin",
                                  address: "5601 N Lamar Blvd, Austin, TX", lat: 30.3216, lng: -97.7250)
        let riverside = Facility.demo(name: "Riverside Arena", city: "Austin",
                                      address: "1900 E Riverside Dr, Austin, TX", lat: 30.2401, lng: -97.7285)
        let mueller = Facility.demo(name: "Mueller Fieldhouse", city: "Austin",
                                    address: "4550 Mueller Blvd, Austin, TX", lat: 30.2985, lng: -97.7050)
        self.facilities = [yard, dome, zilker, north, riverside, mueller]

        // --- Upcoming games ------------------------------------------------------
        // Everything below is dated relative to now so headers/countdowns stay live.
        var builtMatches: [Match] = []
        var builtSlots: [Slot] = []

        func game(_ facility: Facility, start: Date, minutes: Int, size: String, price: Double,
                  vibe: Vibe, gender: String, cap: Int, min: Int, host: PlayerProfile?,
                  confirmed: [PlayerProfile], waitlist: [PlayerProfile] = [],
                  meConfirmed: Bool = false, meWaitlist: Bool = false,
                  desc: String?) {
            let slot = Slot.demo(facility: facility, start: start, minutes: minutes, size: size, price: price)
            var roster = confirmed.map { RosterEntry.confirmed($0.id, at: start) }
            if meConfirmed { roster.append(RosterEntry.confirmed(me, at: start, position: .striker)) }
            roster += waitlist.map { RosterEntry.waitlist($0.id, at: start) }
            if meWaitlist { roster.append(RosterEntry.waitlist(me, at: start)) }
            let match = Match(
                id: UUID(), slotId: slot.id, hostId: host?.id,
                skillLevel: vibe.storedSkillLevel, genderMix: gender,
                playerCap: cap, minPlayers: min, description: desc, status: "open",
                pricePerPlayerCents: 1_499,
                pricingSnapshotId: UUID(), pricingVersion: 1,
                slot: slot, reservations: roster
            )
            builtSlots.append(slot)
            builtMatches.append(match)
        }

        // 1) UP NEXT — I'm confirmed, kicks off in ~2 hours. Drives the hero countdown.
        game(yard, start: hours(2), minutes: 60, size: "6v6", price: 54, vibe: .allLevels,
             gender: "coed", cap: 12, min: 8, host: marcus,
             confirmed: [marcus, sam, leo, aisha, mateo, kenji, noah], meConfirmed: true,
             desc: "Fast, friendly 6v6 on turf. Pinnies provided — just bring black & white shirts.")

        // 2) Tonight, plenty of room.
        game(dome, start: hours(4.5), minutes: 60, size: "5v5", price: 0, vibe: .casual,
             gender: "coed", cap: 10, min: 6, host: diego,
             confirmed: [diego, omar, theo, jonas],
             desc: "Chill after-work run. All levels welcome, we mix teams each game.")

        // 3) Tonight, nearly full, paid → "1 spot left" warm urgency.
        game(zilker, start: hours(6), minutes: 90, size: "7v7", price: 112, vibe: .competitive,
             gender: "mens", cap: 14, min: 10, host: marcus,
             confirmed: [marcus, leo, kenji, mateo, omar, noah, sam, aisha, jonas, priya, diego, theo, jonas],
             desc: "Competitive 7v7. Quick touches, keep it clean.")

        // 4) Tomorrow, FULL with a waitlist → "Full · waitlist open"; I'm on the waitlist.
        game(mueller, start: day(1, hour: 19), minutes: 60, size: "6v6", price: 0, vibe: .casual,
             gender: "coed", cap: 12, min: 8, host: leo,
             confirmed: [leo, sam, aisha, mateo, kenji, noah, omar, theo, jonas, diego, priya, marcus],
             waitlist: [omar, kenji], meWaitlist: true,
             desc: "Popular Tuesday night game — join the waitlist, spots open up often.")

        // 5) Tomorrow, women's, room to spare, new host.
        game(north, start: day(1, hour: 20, minute: 30), minutes: 60, size: "5v5", price: 40, vibe: .casual,
             gender: "womens", cap: 10, min: 6, host: priya,
             confirmed: [priya, aisha, sam],
             desc: "Women's 5v5 — new and returning players both welcome. Come say hi!")

        // 6) In two days, big 7v7, spots left, paid → good Match-detail hero.
        game(zilker, start: day(2, hour: 18, minute: 30), minutes: 90, size: "7v7", price: 112, vibe: .allLevels,
             gender: "coed", cap: 14, min: 10, host: marcus,
             confirmed: [marcus, leo, mateo, kenji, noah, sam, aisha, omar],
             desc: "Weekend warm-up. All levels — we balance the teams so every game's close.")

        // 7) In two days, small-sided.
        game(riverside, start: day(2, hour: 20), minutes: 60, size: "5v5", price: 0, vibe: .casual,
             gender: "coed", cap: 10, min: 6, host: diego,
             confirmed: [diego, theo, jonas, omar, sam],
             desc: "Riverside evening kickabout. Lights are great, turf is fresh.")

        // 8) In three days, coed 6v6.
        game(dome, start: day(3, hour: 11), minutes: 60, size: "6v6", price: 48, vibe: .allLevels,
             gender: "coed", cap: 12, min: 8, host: marcus,
             confirmed: [marcus, leo, kenji, mateo, aisha, sam],
             desc: "Saturday morning game. Coffee run after for anyone keen.")

        // 9) In three days, competitive.
        game(north, start: day(3, hour: 13), minutes: 90, size: "7v7", price: 98, vibe: .competitive,
             gender: "coed", cap: 14, min: 10, host: leo,
             confirmed: [leo, kenji, mateo, omar, noah, sam],
             desc: "Higher-tempo 7v7 for folks who want a proper runaround.")

        self.matches = builtMatches
        self.slots = builtSlots

        // --- The player's own profile (feeds host-gating, prefs, quick-join) ------
        self.profile = Profile(
            id: me, displayName: "Alex Morgan", preferredPosition: .striker, avatarURL: nil,
            avatarPreset: "ball", skillLevel: nil, isHost: false, hostRating: nil, hostRatingCount: 0,
            isAdmin: false, bio: nil, gamesPlayed: 27, hostedGamesCount: 0,
            onboardingCompleted: true,
            prefs: PlayerPrefs(preferredDays: [2, 4, 6], preferredTimesOfDay: ["evening"],
                               defaultPosition: .striker, defaultNote: nil)
        )

        // Favorite a couple of facilities so the feed's hearts read as filled.
        self.favorites = [yard.id, zilker.id]

        // --- Stats hub -----------------------------------------------------------
        // A spread of logged games across three weeks: a strong recent week, a
        // hat-trick, a clean sheet, a goalkeeper cameo, and 3+ different venues so
        // the badge row lights up.
        self.stats = DemoData.buildStats(
            me: me,
            venues: [yard, dome, zilker, north, riverside, mueller]
        )
    }

    // MARK: - Stats fixtures

    private static func buildStats(me: UUID, venues: [Facility]) -> [GameStat] {
        let cal = Calendar.current
        func daysAgo(_ d: Int, hour: Int = 19) -> Date {
            let base = cal.date(byAdding: .day, value: -d, to: Date()) ?? Date()
            return cal.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
        }

        // (venue, daysAgo, goals, assists, result, rating, cleanSheet, position)
        let rows: [(Facility, Int, Int, Int, String, Int, Bool, String)] = [
            (venues[0], 1,  2, 1, "win",  9, false, "st"),   // this week
            (venues[1], 3,  1, 2, "win",  8, false, "cm"),   // this week
            (venues[2], 5,  0, 0, "draw", 7, false, "cb"),   // this week
            (venues[3], 9,  3, 0, "win",  9, false, "st"),   // last week — hat-trick
            (venues[4], 11, 1, 1, "loss", 6, false, "cm"),   // last week
            (venues[5], 13, 0, 1, "win",  8, true,  "gk"),   // last week — clean sheet + GK
            (venues[2], 17, 2, 0, "win",  8, false, "st"),   // two weeks ago
            (venues[0], 19, 0, 2, "draw", 7, false, "cm"),   // two weeks ago
        ]

        return rows.map { venue, d, goals, assists, result, rating, clean, position in
            let start = daysAgo(d)
            let slot = Slot.demo(facility: venue, start: start, minutes: 60, size: "6v6", price: 0)
            let match = Match(
                id: UUID(), slotId: slot.id, hostId: nil,
                skillLevel: "all", genderMix: "coed", playerCap: 12, minPlayers: 8,
                description: nil, status: "open", pricePerPlayerCents: 1_499,
                pricingSnapshotId: UUID(), pricingVersion: 1, slot: slot,
                reservations: [
                    RosterEntry.confirmed(
                        me,
                        at: start,
                        position: PlayerPosition(normalizing: position)
                    )
                ]
            )
            return GameStat(id: UUID(), matchId: match.id, playerId: me, goals: goals,
                            assists: assists, result: result, selfRating: rating,
                            cleanSheet: clean, match: match)
        }
    }
}

// MARK: - Small builders

private enum Player {
    /// Rotates through the preset catalog so demo rosters show the real avatar art
    /// rather than a wall of initials.
    private static var nextAvatar = 0

    static func make(_ name: String, games: Int, hostRating: Double? = nil,
                     hostRatingCount: Int? = nil, hosted: Int? = nil) -> PlayerProfile {
        defer { nextAvatar += 1 }
        let preset = PresetAvatar.all[nextAvatar % PresetAvatar.all.count].slug
        return PlayerProfile(id: UUID(), displayName: name, avatarURL: nil,
                             avatarPreset: preset, skillLevel: nil,
                             gamesPlayed: games, hostRating: hostRating,
                             hostRatingCount: hostRatingCount, hostedGamesCount: hosted)
    }
}

private extension Facility {
    static func demo(name: String, city: String, address: String, lat: Double, lng: Double,
                     gateCode: String? = nil, parking: String? = nil) -> Facility {
        Facility(
            id: UUID(), name: name, address: address, city: city,
            latitude: lat, longitude: lng, contactPhone: nil, photoURL: nil,
            status: .active, entrancePhotoURL: nil, gateCode: gateCode,
            parkingLatitude: parking != nil ? lat : nil,
            parkingLongitude: parking != nil ? lng : nil,
            parkingNote: parking
        )
    }
}

private extension Slot {
    static func demo(facility: Facility, start: Date, minutes: Int, size: String, price: Double) -> Slot {
        Slot(
            id: UUID(), facilityId: facility.id, startTime: start,
            endTime: start.addingTimeInterval(TimeInterval(minutes * 60)),
            fieldSize: size, basePrice: price, status: "open", facility: facility,
            origin: .rule, field: SlotField(surface: "Turf")
        )
    }
}

private extension RosterEntry {
    static func confirmed(_ id: UUID, at date: Date, position: PlayerPosition = .any) -> RosterEntry {
        RosterEntry(playerId: id, status: "confirmed", createdAt: date.addingTimeInterval(-86_400),
                    position: position, note: nil, paymentDeadline: nil)
    }
    static func waitlist(_ id: UUID, at date: Date) -> RosterEntry {
        RosterEntry(playerId: id, status: "waitlist", createdAt: date.addingTimeInterval(-3_600),
                    position: .any, note: nil, paymentDeadline: nil)
    }
}
#endif
