//
//  GamesViewModel.swift
//  Game Finded
//
//  Drives the Games tab: loads joinable games (grouped by day in the view) and,
//  for approved hosts, the open slots they can turn into games. Players join/leave;
//  the roster cap is enforced in the database.
//

import Foundation
import Observation
import Supabase
import CoreLocation

@MainActor
@Observable
final class GamesViewModel {

    enum LoadState {
        case loading
        case loaded
        case error(String)
    }

    enum JoinState: Equatable {
        case idle
        case reviewing
        case creatingPayment
        case awaitingPayment
        case confirmingReservation
        case paymentPending
        case confirmed
        case failed(String)

        var isProcessing: Bool {
            switch self {
            case .creatingPayment, .awaitingPayment, .confirmingReservation: true
            default: false
            }
        }
    }

    enum ScheduleFilter: String, CaseIterable, Identifiable {
        case tonight
        case tomorrow
        case weekend

        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    private(set) var state: LoadState = .loading
    private(set) var matches: [Match] = []
    private(set) var openSlots: [Slot] = []       // only used by hosts, to create games
    private(set) var currentUserId: UUID?
    private(set) var isHost = false
    /// Name + avatar for everyone on any roster, so cards/detail can show them.
    private(set) var players: [UUID: PlayerProfile] = [:]
    /// Personal boundaries loaded through a blocker-only RPC. This never contains
    /// users who blocked the current player, so it cannot enumerate incoming blocks.
    private(set) var blockedUserIds: Set<UUID> = []
    /// Post-game bookkeeping: which finished games the user has acted on.
    private(set) var loggedMatchIds: Set<UUID> = []
    private(set) var ratedMatchIds: Set<UUID> = []

    /// The player's last-known location for near-me sorting; nil until granted.
    private(set) var userLocation: CLLocationCoordinate2D?

    /// Facilities the player has favorited; boosts them in the ranking + drives the heart.
    private(set) var favoriteFacilityIds: Set<UUID> = []
    /// The player's saved matchmaking preferences, fed into the ranker.
    private(set) var prefs: PlayerPrefs = PlayerPrefs()
    /// The player's preferred position, so keeper-needed games can nudge keepers up.
    private(set) var playerPosition: PlayerPosition?

    /// True only after the latest feed came from Supabase.
    private(set) var hasVerifiedLatest = false
    private(set) var joinStates: [UUID: JoinState] = [:]

    /// One-off error from a host/join/leave action, shown as an alert.
    var actionError: String?

    /// A staged leave awaiting the player's confirmation: the server-computed refund
    /// + tier for the dialog. Set by `leave(_:)`/`beginLeave(_:)` for paid games,
    /// consumed by `confirmLeave()`.
    private(set) var pendingLeave: PendingLeave?

    struct PendingLeave: Equatable {
        let matchId: UUID
        let amount: Decimal
        let tier: RefundTier
    }

    // MARK: - Feed filters (session-only; Supabase remains the sole data store)

    var scheduleFilter: ScheduleFilter?
    var vibeFilter: Vibe?
    var genderFilter: String?
    var spotsOnly = false
    var radiusFilter: Double?   // miles; nil = any distance

    private let matchService: MatchServicing
    private let slotService: SlotServicing
    private let profileService: ProfileServicing
    private let statsService: StatsServicing
    private let session: SessionProviding
    private let notifications: NotificationScheduling
    private let calendar: CalendarWriting
    private let location: LocationProviding
    private let payments: PaymentServicing
    private let reviewPrompt: ReviewPromptServicing
    private let safetyService: SafetyServicing

    private var realtimeStarted = false

    init(
        matchService: MatchServicing = MatchService(),
        slotService: SlotServicing = SlotService(),
        profileService: ProfileServicing = ProfileService(),
        statsService: StatsServicing = StatsService(),
        session: SessionProviding = SupabaseSessionProvider(),
        notifications: NotificationScheduling = NotificationService(),
        calendar: CalendarWriting = CalendarService(),
        location: LocationProviding = LocationService(),
        payments: PaymentServicing? = nil,
        reviewPrompt: ReviewPromptServicing? = nil,
        safetyService: SafetyServicing? = nil
    ) {
        self.matchService = matchService
        self.slotService = slotService
        self.profileService = profileService
        self.statsService = statsService
        self.session = session
        self.notifications = notifications
        self.calendar = calendar
        self.location = location
        // Constructed here (not as default args) so these main-actor-isolated
        // initializers are called from this main-actor-isolated init.
        self.payments = payments ?? PaymentService()
        self.reviewPrompt = reviewPrompt ?? ReviewPromptService()
        self.safetyService = safetyService ?? SafetyService()
    }

    func load() async {
        hasVerifiedLatest = false
        do {
            currentUserId = await session.currentUserID()
            // Snapshot the roster we had before this refresh, to diff for promotions.
            let previousMatches = self.matches
            async let matchesTask = matchService.fetchOpenMatches()
            async let slotsTask = slotService.fetchOpenSlots()
            async let profileTask = profileService.fetchMyProfile()
            async let favoritesTask = profileService.favoriteFacilityIds()

            self.matches = try await matchesTask
            // Host-only inventory is secondary to the player feed. A facility
            // inventory outage must never block a verified player checkout.
            self.openSlots = (try? await slotsTask) ?? self.openSlots
            let paymentStates = try await payments.fetchLatestPaymentStates(
                matchIds: self.matches.map(\.id)
            )
            await processPromotions(previous: previousMatches, current: self.matches)
            applyPaymentRecovery(paymentStates)
            // One profile read powers host-gating, ranking prefs, and keeper nudges.
            if let profile = try? await profileTask {
                isHost = profile.isHost
                prefs = profile.prefs ?? PlayerPrefs()
                playerPosition = profile.preferredPosition
                maybeRequestReview(gamesPlayed: profile.gamesPlayed ?? 0)
            }
            favoriteFacilityIds = (try? await favoritesTask) ?? favoriteFacilityIds
            await loadNames()
            loggedMatchIds = (try? await statsService.fetchLoggedMatchIds()) ?? loggedMatchIds
            ratedMatchIds = (try? await profileService.fetchRatedMatchIds()) ?? ratedMatchIds
            state = .loaded
            hasVerifiedLatest = true
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    /// Ensures a deep-linked match is available in `matches`; reloads the feed if it
    /// isn't already in memory. (No fetch-by-id endpoint yet, so a game outside the
    /// open feed will still fall through to the detail screen's "unavailable" state.)
    func ensureLoaded(matchId: UUID) async {
        guard !matches.contains(where: { $0.id == matchId }) else { return }
        await load()
    }

    // MARK: - Near-me discovery

    /// Requests a one-shot location fix (when-in-use) for distance sorting. Only
    /// asks once; a denial/unavailable leaves `userLocation` nil so the feed still
    /// works — everything below treats "no location" as a graceful no-op.
    func requestLocation() async {
        guard userLocation == nil else { return }
        userLocation = await location.requestCurrentLocation()
    }

    /// The facility coordinate a match is played at, or nil if it has none.
    static func coordinate(for match: Match) -> CLLocationCoordinate2D? {
        guard let lat = match.slot?.facility?.latitude,
              let lon = match.slot?.facility?.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Straight-line miles from the user to a match's facility, or nil when either
    /// the user location or the facility coordinate is unknown.
    func distanceMiles(to match: Match) -> Double? {
        guard let userLocation, let coord = Self.coordinate(for: match) else { return nil }
        let from = CLLocation(latitude: userLocation.latitude, longitude: userLocation.longitude)
        let to = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        return from.distance(from: to) / 1609.344   // meters → miles
    }

    /// Nearest-first ordering. Games with no known distance (missing coordinate or
    /// no user location) sink to the bottom, keeping their original relative order.
    func sortedByDistance(_ matches: [Match]) -> [Match] {
        matches.enumerated().sorted { lhs, rhs in
            if lhs.element.isFull != rhs.element.isFull {
                return !lhs.element.isFull
            }
            switch (distanceMiles(to: lhs.element), distanceMiles(to: rhs.element)) {
            case let (l?, r?): return l < r
            case (_?, nil):    return true               // known distance first
            case (nil, _?):    return false
            case (nil, nil):   return lhs.offset < rhs.offset   // stable for the rest
            }
        }.map(\.element)
    }

    /// Keeps only games within `miles` (inclusive). A nil radius means no filter;
    /// with a radius set, games whose distance is unknown are dropped.
    func matches(_ matches: [Match], within miles: Double?) -> [Match] {
        guard let miles else { return matches }
        return matches.filter { match in
            guard let distance = distanceMiles(to: match) else { return false }
            return distance <= miles
        }
    }

    // MARK: - Ranking & up-next

    /// The player's next confirmed game, surfaced as an "Up Next" hero.
    var upNextMatch: Match? {
        MatchRanker.upNext(from: matches, userId: currentUserId)
    }

    /// "Same time next week?" rebook target for a game the player just finished —
    /// the soonest matching future game, or nil (the CTA hides).
    func rebookSuggestion(for match: Match) -> Match? {
        RebookSuggestion.nextWeek(after: match, in: matches)
    }

    /// Post-game prompt shown above the feed: the most recently ended game the user
    /// was confirmed in but hasn't logged yet, and hasn't dismissed. At most one, and
    /// Up Next takes precedence — nothing here while a live game is coming up.
    var postGamePrompt: Match? {
        guard upNextMatch == nil else { return nil }
        let now = Date()
        return matches
            .filter {
                ($0.slot?.endTime ?? .distantFuture) <= now
                    && $0.isConfirmed(by: currentUserId)
                    && !loggedMatchIds.contains($0.id)
                    && !dismissedPostGame.contains($0.id)
            }
            .sorted { ($0.slot?.endTime ?? .distantPast) > ($1.slot?.endTime ?? .distantPast) }
            .first
    }

    /// Session-only dismissals of the post-game prompt.
    private(set) var dismissedPostGame: Set<UUID> = []
    func dismissPostGame(_ matchId: UUID) { dismissedPostGame.insert(matchId) }

    /// Marks a game as logged locally the moment the stat sheet saves, so the
    /// post-game prompt disappears immediately instead of waiting on the refetch
    /// (which can be slow, or silently keep the stale set when it fails).
    func markStatsLogged(_ matchId: UUID) { loggedMatchIds.insert(matchId) }

    /// Rates a host for a finished game (used by the home post-game follow-up).
    @discardableResult
    func rateHost(_ match: Match, stars: Int) async -> Bool {
        guard let hostId = match.hostId else { return false }  // hostless games have no host to rate
        do {
            try await profileService.rateHost(matchId: match.id, hostId: hostId, stars: stars)
            await load()
            return true
        } catch {
            return false
        }
    }

    /// Orders a list of matches by relevance (distance, accessibility, urgency,
    /// favorites, prefs, timing, keeper need). Stable for equal scores.
    func ranked(_ list: [Match]) -> [Match] {
        let scored = list.map { match in
            (match, MatchRanker.score(
                match: match,
                playerPosition: playerPosition,
                playerLocation: userLocation,
                favoriteFacilityIds: favoriteFacilityIds,
                prefs: prefs
            ))
        }
        return scored.enumerated()
            .sorted {
                if $0.element.0.isFull != $1.element.0.isFull {
                    return !$0.element.0.isFull
                }
                return $0.element.1 != $1.element.1
                    ? $0.element.1 > $1.element.1
                    : $0.offset < $1.offset
            }
            .map { $0.element.0 }
    }

    // MARK: - Filtering

    /// Upcoming matches passing the current vibe/gender/spots/distance filters.
    func visibleMatches() -> [Match] {
        let now = Date()
        let base = matches.filter { match in
            (match.slot?.startTime ?? .distantPast) > now
                && (vibeFilter == nil || match.vibe == vibeFilter)
                && (genderFilter == nil || match.genderMix == genderFilter)
                && (!spotsOnly || !match.isFull)
                && matchesSchedule(match, now: now)
        }
        let boundarySafe = SafetyVisibility.discoveryMatches(
            base,
            currentUserID: currentUserId,
            blockedUserIDs: blockedUserIds
        )
        return matches(boundarySafe, within: radiusFilter)
    }

    /// Refreshes blocker-owned relationships independently from the primary feed.
    /// Failure is intentionally nonfatal: game/payment state still loads, while the
    /// previous block snapshot remains in force.
    func loadSafetyBoundaries() async {
        if let blocks = try? await safetyService.fetchMyBlocks() {
            blockedUserIds = Set(blocks.map(\.blockedUserID))
        }
    }

    func isBlocked(_ userId: UUID?) -> Bool {
        userId.map(blockedUserIds.contains) ?? false
    }

    func hasSharedBlockConflict(_ match: Match) -> Bool {
        SafetyVisibility.hasSharedGameConflict(
            match,
            currentUserID: currentUserId,
            blockedUserIDs: blockedUserIds
        )
    }

    var hasActiveFilters: Bool {
        scheduleFilter != nil || vibeFilter != nil || genderFilter != nil || spotsOnly || radiusFilter != nil
    }

    func clearFilters() {
        scheduleFilter = nil
        vibeFilter = nil
        genderFilter = nil
        spotsOnly = false
        radiusFilter = nil
    }

    // MARK: - Favorites

    /// Adds/removes a favorite facility and keeps the local set in sync so the feed
    /// re-ranks immediately. Optimism is safe here — a failure just re-surfaces.
    /// The confirming tap is fired at the tap site (the card's heart) so it lands
    /// instantly rather than after this network round-trip; only the failure buzz
    /// is owned here.
    func toggleFavorite(facilityId: UUID) async {
        let wasFavorite = favoriteFacilityIds.contains(facilityId)
        do {
            if wasFavorite {
                try await profileService.removeFavorite(facilityId: facilityId)
                favoriteFacilityIds.remove(facilityId)
            } else {
                try await profileService.addFavorite(facilityId: facilityId)
                favoriteFacilityIds.insert(facilityId)
            }
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    private func matchesSchedule(_ match: Match, now: Date) -> Bool {
        guard let scheduleFilter else { return true }
        guard let kickoff = match.slot?.startTime else { return false }
        let calendar = Calendar.current
        switch scheduleFilter {
        case .tonight:
            return calendar.isDate(kickoff, inSameDayAs: now) && kickoff >= now
        case .tomorrow:
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return false }
            return calendar.isDate(kickoff, inSameDayAs: tomorrow)
        case .weekend:
            let today = calendar.startOfDay(for: now)
            let currentWeekday = calendar.component(.weekday, from: today)
            let start: Date
            let dayCount: Int
            if currentWeekday == 1 {
                start = today
                dayCount = 1
            } else {
                let daysUntilSaturday = currentWeekday == 7 ? 0 : 7 - currentWeekday
                guard let saturday = calendar.date(
                    byAdding: .day,
                    value: daysUntilSaturday,
                    to: today
                ) else { return false }
                start = saturday
                dayCount = 2
            }
            guard let end = calendar.date(byAdding: .day, value: dayCount, to: start) else {
                return false
            }
            return kickoff >= start && kickoff < end
        }
    }

    /// Fetches name + avatar for every player/host across all loaded matches.
    private func loadNames() async {
        var ids = Set<UUID>()
        for match in matches {
            if let hostId = match.hostId { ids.insert(hostId) }
            for entry in match.reservations { ids.insert(entry.playerId) }
        }
        if let fetched = try? await profileService.fetchPlayers(ids: Array(ids)) {
            players.merge(fetched) { _, new in new }
        }
    }

    /// Subscribes to reservation changes so spots-left / rosters update live.
    /// Any insert/update/delete (someone joins, leaves, or gets promoted off the
    /// waitlist) triggers a refresh. Safe to call repeatedly — only starts once.
    func startRealtime() {
        guard !realtimeStarted else { return }
        realtimeStarted = true
        Task { [weak self] in
            let channel = SupabaseManager.shared.client.channel("public:reservations")
            let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "reservations")
            await channel.subscribe()
            for await _ in changes {
                await self?.load()
            }
        }
    }

    func host(
        slot: Slot,
        skillLevel: String,
        genderMix: String,
        playerCap: Int,
        minPlayers: Int,
        description: String?
    ) async {
        do {
            try await matchService.hostMatch(
                slotId: slot.id,
                skillLevel: skillLevel,
                genderMix: genderMix,
                playerCap: playerCap,
                minPlayers: minPlayers,
                description: description
            )
            Haptics.success()
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    @discardableResult
    func join(_ match: Match, position: PlayerPosition, note: String?) async -> Bool {
        guard !joinState(for: match.id).isProcessing else { return false }
        guard hasVerifiedLatest, case .loaded = state else {
            let message = "We couldn’t verify the latest price or availability. Retry before joining."
            joinStates[match.id] = .failed(message)
            actionError = message
            return false
        }
        let joiningWaitlist = match.isFull

        if !joiningWaitlist, !match.hasAuthoritativePrice {
            Haptics.warning()
            actionError = "The price for this game is unavailable. Refresh before joining."
            joinStates[match.id] = .failed(actionError ?? "")
            return false
        }

        do {
            if joiningWaitlist {
                joinStates[match.id] = .confirmingReservation
                try await matchService.joinWaitlist(matchId: match.id, position: position, note: note)
            } else {
                guard let quote = PaymentQuote(match: match) else { throw PaymentError.priceChanged }
                try await payments.payAndJoin(
                    matchId: match.id,
                    quote: quote,
                    position: position,
                    note: note,
                    onProgress: { [weak self] progress in
                        guard let self else { return }
                        switch progress {
                        case .creatingPayment: self.joinStates[match.id] = .creatingPayment
                        case .awaitingPayment: self.joinStates[match.id] = .awaitingPayment
                        case .confirmingReservation: self.joinStates[match.id] = .confirmingReservation
                        }
                    }
                )
            }
            if joiningWaitlist {
                Haptics.success()
            } else {
                HapticEngine.shared.playJoin()
                await scheduleReminders(for: match)
            }
            await load()
            joinStates[match.id] = .confirmed
            return true
        } catch PaymentError.cancelled {
            Haptics.tap()
            joinStates[match.id] = .reviewing
            return false
        } catch PaymentError.priceChanged {
            Haptics.warning()
            actionError = "The price changed. Refresh the game and confirm the current total."
            joinStates[match.id] = .failed(actionError ?? "")
            return false
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
            joinStates[match.id] = .failed(actionError ?? "")
            return false
        }
    }

    func joinState(for matchId: UUID) -> JoinState {
        joinStates[matchId] ?? .idle
    }

    /// Rebuilds interrupted-checkout presentation from the Supabase ledger. Never
    /// overwrites an active PaymentSheet flow, but a confirmed server reservation
    /// always wins immediately.
    private func applyPaymentRecovery(_ states: [UUID: PaymentRecoveryStatus]) {
        for match in matches {
            if match.isConfirmed(by: currentUserId) {
                joinStates[match.id] = .confirmed
                continue
            }
            guard !joinState(for: match.id).isProcessing else { continue }
            switch states[match.id] {
            case .pending, .succeeded:
                joinStates[match.id] = .paymentPending
            case .failed:
                joinStates[match.id] = .failed(
                    "Payment wasn’t completed. Review the game and try again."
                )
            case nil:
                if joinState(for: match.id) == .paymentPending {
                    joinStates[match.id] = .idle
                }
            }
        }
    }

    func beginReview(_ matchId: UUID) {
        guard !joinState(for: matchId).isProcessing else { return }
        joinStates[matchId] = .reviewing
    }

    func endReview(_ matchId: UUID) {
        guard !joinState(for: matchId).isProcessing else { return }
        joinStates[matchId] = .idle
    }

    /// Restores the feed's original one-tap join only when the player has already
    /// chosen a default position and this feed load verified live availability/pricing.
    func quickJoinEligible(_ match: Match) -> Bool {
        guard hasVerifiedLatest, case .loaded = state else { return false }
        guard prefs.defaultPosition != nil else { return false }
        switch joinState(for: match.id) {
        case .creatingPayment, .awaitingPayment, .confirmingReservation, .paymentPending, .confirmed:
            return false
        case .idle, .reviewing, .failed:
            break
        }
        return match.hasAuthoritativePrice
            && match.spotsLeft > 0
            && !match.isJoined(by: currentUserId)
            && !match.isHosted(by: currentUserId)
    }

    /// Uses the same payment-ledger and price-verification flow as Review & Pay;
    /// Quick Join changes only the interaction, never the checkout guarantees.
    @discardableResult
    func quickJoin(_ match: Match) async -> Bool {
        guard quickJoinEligible(match), let position = prefs.defaultPosition else { return false }
        return await join(match, position: position, note: prefs.defaultNote)
    }

    /// Saves the canonical default in the Supabase profile; no app-owned persistence.
    func rememberDefaultPosition(_ position: PlayerPosition) async {
        var updated = prefs
        updated.defaultPosition = position
        prefs = updated
        do {
            try await profileService.updatePrefs(updated)
        } catch {
            // Non-fatal — the remembered value still applies for this session.
            actionError = Self.friendly(error)
        }
    }

    // MARK: - "Changed my mind" undo

    /// Whether to show the quiet full-refund undo: the player is confirmed and still
    /// inside the 10-minute grace window (and the game is >24h out).
    func canUndoJoin(_ match: Match, now: Date = Date()) -> Bool {
        match.isConfirmed(by: currentUserId) && match.isInGraceWindow(for: currentUserId, now: now)
    }

    @discardableResult
    func cancelMatch(_ match: Match) async -> Bool {
        do {
            try await matchService.cancelMatch(matchId: match.id)
            cancelReminders(for: match.id)
            Haptics.success()
            await load()
            return true
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
            return false
        }
    }

    func updateMatch(_ match: Match, skillLevel: String, genderMix: String, playerCap: Int, minPlayers: Int, description: String?) async {
        do {
            try await matchService.updateMatch(
                matchId: match.id,
                skillLevel: skillLevel,
                genderMix: genderMix,
                playerCap: playerCap,
                minPlayers: minPlayers,
                description: description
            )
            Haptics.success()
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    /// Entry point for leaving. A paid reservation must go through the refund
    /// preview + confirmation (`beginLeave` → `confirmLeave`) and never a plain
    /// `leave`; the host's server-created exempt reservation can leave immediately.
    func leave(_ match: Match) async {
        if hasPayment(for: match) {
            await beginLeave(match)
        } else {
            await performHostLeave(match)
        }
    }

    /// Step 1 of a paid leave: fetch the server-computed refund + tier and stage a
    /// confirmation. Nothing is removed until `confirmLeave()`.
    func beginLeave(_ match: Match) async {
        do {
            let preview = try await payments.previewRefund(matchId: match.id)
            pendingLeave = PendingLeave(matchId: match.id, amount: preview.amount, tier: preview.tier)
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    /// Step 2: execute the staged paid leave — refund + remove, server-side.
    /// Returns the refunded amount (nil if nothing was staged or the user backed out).
    @discardableResult
    func confirmLeave() async -> Decimal? {
        guard let pending = pendingLeave else { return nil }
        pendingLeave = nil
        do {
            let refund = try await payments.leavePaidMatch(matchId: pending.matchId)
            cancelReminders(for: pending.matchId)
            Haptics.success()
            await load()
            return refund
        } catch PaymentError.cancelled {
            Haptics.tap()
            return nil
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
            return nil
        }
    }

    /// Dismisses a staged leave without acting.
    func cancelLeave() { pendingLeave = nil }

    /// The host-only path: the server records the host's covered spot as an
    /// explicit exemption, separate from the game's positive player price.
    private func performHostLeave(_ match: Match) async {
        do {
            try await matchService.leave(matchId: match.id)
            cancelReminders(for: match.id)
            Haptics.tap()
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    /// A reservation involves money when the game is paid and the viewer isn't the
    /// host — the host's roster entry is covered by the explicit host exemption.
    private func hasPayment(for match: Match) -> Bool {
        match.isPaid && !match.isHosted(by: currentUserId)
    }

    // MARK: - Pending-payment claim (promoted off the waitlist)

    /// The pay-by deadline if the current user holds a promoted, unpaid spot.
    func claimDeadline(for match: Match) -> Date? { match.claimDeadline(for: currentUserId) }

    /// When the current user joined — anchors the grace-window undo affordance.
    func joinedAt(of match: Match) -> Date? { match.joinedAt(of: currentUserId) }

    /// Whether the current user is still inside the full-refund grace window.
    func isInGraceWindow(_ match: Match, now: Date = Date()) -> Bool {
        match.isInGraceWindow(for: currentUserId, now: now)
    }

    /// Pays for a promoted (`pending_payment`) spot via the PaymentSheet path; the
    /// server flips it to confirmed. The celebration (`playJoin`) isn't fired here —
    /// it's driven by the confirmed flip detected on reload, so it plays exactly when
    /// the entry actually becomes confirmed. Cancelling Apple Pay is a benign no-op.
    func payForClaim(_ match: Match) async {
        guard !joinState(for: match.id).isProcessing else { return }
        if !hasVerifiedLatest {
            actionError = "We couldn’t verify the latest price or availability. Retry before paying."
            joinStates[match.id] = .failed(actionError ?? "")
            return
        }
        do {
            guard let quote = PaymentQuote(match: match) else { throw PaymentError.priceChanged }
            try await payments.payForClaim(
                matchId: match.id,
                quote: quote,
                onProgress: { [weak self] progress in
                    guard let self else { return }
                    switch progress {
                    case .creatingPayment: self.joinStates[match.id] = .creatingPayment
                    case .awaitingPayment: self.joinStates[match.id] = .awaitingPayment
                    case .confirmingReservation: self.joinStates[match.id] = .confirmingReservation
                    }
                }
            )
            await load()
            joinStates[match.id] = .confirmed
        } catch PaymentError.cancelled {
            Haptics.tap()
            joinStates[match.id] = .idle
        } catch PaymentError.priceChanged {
            Haptics.warning()
            actionError = "The price changed. Refresh the game and confirm the current total."
            joinStates[match.id] = .failed(actionError ?? "")
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
            joinStates[match.id] = .failed(actionError ?? "")
        }
    }

    // MARK: - Realtime promotion diffing

    /// Match ids we've already scheduled a claim notification for, so a promotion
    /// notifies exactly once even across repeated reloads.
    private var claimNotified: Set<UUID> = []

    /// Diffs the user's roster status across a reload and reacts to promotions:
    /// waitlist→pending_payment surfaces the claim nudge (banner is state-driven; a
    /// one-shot notification + gentle tap here); a flip to confirmed celebrates.
    private func processPromotions(previous: [Match], current: [Match]) async {
        for event in RosterPromotion.events(previous: previous, current: current, userId: currentUserId) {
            switch event {
            case let .promotedToClaim(matchId, deadline):
                await notifyClaim(matchId: matchId, deadline: deadline)
                Haptics.tap()
            case .claimConfirmed:
                // The spot is truly yours now — celebrate.
                HapticEngine.shared.playJoin()
            }
        }
    }

    /// Schedules the "a spot opened" claim notification once per promotion.
    private func notifyClaim(matchId: UUID, deadline: Date?) async {
        guard !claimNotified.contains(matchId) else { return }
        claimNotified.insert(matchId)
        let by = deadline.map { " by \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
        await notifications.scheduleGameReminder(
            id: "claim-\(matchId.uuidString)",
            title: "A spot opened",
            body: "A spot opened — claim it\(by).",
            // Fire promptly; the deadline itself lives in the body copy.
            at: Date().addingTimeInterval(2),
            matchId: matchId
        )
    }

    /// Schedules the existing logistics reminder plus a second prompt fifteen
    /// minutes before kickoff to start a Soccer workout. Identifiers are stable,
    /// so rescheduling the same game remains idempotent.
    private func scheduleReminders(for match: Match) async {
        guard let slot = match.slot else { return }
        let place = slot.facility?.name ?? "your game"
        let time = slot.startTime.formatted(date: .omitted, time: .shortened)

        let logisticsReminder = slot.startTime.addingTimeInterval(-2 * 3600)
        if logisticsReminder > Date() {
            await notifications.scheduleGameReminder(
                id: match.id.uuidString,
                title: "Game in 2 hours",
                body: "\(slot.fieldSize) at \(place) — kicks off \(time).",
                at: logisticsReminder,
                matchId: match.id
            )
        }

        let healthReminder = slot.startTime.addingTimeInterval(-15 * 60)
        if healthReminder > Date() {
            await notifications.scheduleGameReminder(
                id: healthReminderID(for: match.id),
                title: "Track your game",
                body: "Start a Soccer workout on your Apple Watch or Apple Health-connected wearable.",
                at: healthReminder,
                matchId: match.id
            )
        }
    }

    private func cancelReminders(for matchID: UUID) {
        notifications.cancelGameReminder(id: matchID.uuidString)
        notifications.cancelGameReminder(id: healthReminderID(for: matchID))
    }

    private func healthReminderID(for matchID: UUID) -> String {
        "health-\(matchID.uuidString)"
    }

    /// Adds the game to the user's Apple Calendar. Returns false if unavailable/denied.
    func addToCalendar(_ match: Match) async -> Bool {
        guard let slot = match.slot else { return false }
        let ok = await calendar.addEvent(
            title: "\(slot.fieldSize) soccer at \(slot.facility?.name ?? "the facility")",
            location: slot.facility?.address,
            start: slot.startTime,
            end: slot.endTime,
            notes: match.description
        )
        ok ? Haptics.success() : Haptics.warning()
        return ok
    }

    // MARK: - App Store rating ask

    /// Asks for a rating once the player's second game has completed — a real
    /// fan by then — and never again after the first ask. Fires on the reload
    /// that observes the tenure count, so a fresh install never sees it.
    private func maybeRequestReview(gamesPlayed: Int) {
        guard ReviewPromptPolicy.shouldRequest(
            gamesPlayed: gamesPlayed,
            hasAlreadyRequested: reviewPrompt.hasRequestedReview
        ) else { return }
        reviewPrompt.requestReview()
    }

    private static func friendly(_ error: Error) -> String {
        let message = error.localizedDescription
        if message.localizedCaseInsensitiveContains("full") {
            return "This game just filled up — grab another one!"
        }
        if message.localizedCaseInsensitiveContains("no longer available") {
            return "That slot was just claimed by someone else."
        }
        if message.localizedCaseInsensitiveContains("approved hosts") {
            return "Only approved hosts can create games."
        }
        return message.isEmpty ? "Something went wrong. Please try again." : message
    }
}
