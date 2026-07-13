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

@MainActor
@Observable
final class GamesViewModel {

    enum LoadState {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var matches: [Match] = []
    private(set) var openSlots: [Slot] = []       // only used by hosts, to create games
    private(set) var currentUserId: UUID?
    private(set) var isHost = false
    /// Name + avatar for everyone on any roster, so cards/detail can show them.
    private(set) var players: [UUID: PlayerProfile] = [:]
    /// Post-game bookkeeping: which finished games the user has acted on.
    private(set) var loggedMatchIds: Set<UUID> = []
    private(set) var ratedMatchIds: Set<UUID> = []

    /// One-off error from a host/join/leave action, shown as an alert.
    var actionError: String?

    private let matchService: MatchServicing
    private let slotService: SlotServicing
    private let profileService: ProfileServicing
    private let statsService: StatsServicing
    private let session: SessionProviding
    private let notifications: NotificationScheduling
    private let calendar: CalendarWriting

    private var realtimeStarted = false

    init(
        matchService: MatchServicing = MatchService(),
        slotService: SlotServicing = SlotService(),
        profileService: ProfileServicing = ProfileService(),
        statsService: StatsServicing = StatsService(),
        session: SessionProviding = SupabaseSessionProvider(),
        notifications: NotificationScheduling = NotificationService(),
        calendar: CalendarWriting = CalendarService()
    ) {
        self.matchService = matchService
        self.slotService = slotService
        self.profileService = profileService
        self.statsService = statsService
        self.session = session
        self.notifications = notifications
        self.calendar = calendar
    }

    func load() async {
        do {
            currentUserId = await session.currentUserID()
            async let matchesTask = matchService.fetchOpenMatches()
            async let slotsTask = slotService.fetchOpenSlots()
            async let hostTask = profileService.fetchIsHost()

            self.matches = try await matchesTask
            self.openSlots = try await slotsTask
            self.isHost = (try? await hostTask) ?? false
            await loadNames()
            loggedMatchIds = (try? await statsService.fetchLoggedMatchIds()) ?? loggedMatchIds
            ratedMatchIds = (try? await profileService.fetchRatedMatchIds()) ?? ratedMatchIds
            state = .loaded
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    /// Fetches name + avatar for every player/host across all loaded matches.
    private func loadNames() async {
        var ids = Set<UUID>()
        for match in matches {
            ids.insert(match.hostId)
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

    func join(_ match: Match, position: String, note: String?) async {
        do {
            try await matchService.join(matchId: match.id, position: position, note: note)
            HapticEngine.shared.playJoin()
            await scheduleReminder(for: match)
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    @discardableResult
    func cancelMatch(_ match: Match) async -> Bool {
        do {
            try await matchService.cancelMatch(matchId: match.id)
            notifications.cancelGameReminder(id: match.id.uuidString)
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

    func leave(_ match: Match) async {
        do {
            try await matchService.leave(matchId: match.id)
            notifications.cancelGameReminder(id: match.id.uuidString)
            Haptics.tap()
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
    }

    /// Schedules a local reminder two hours before kickoff (skipped if sooner).
    private func scheduleReminder(for match: Match) async {
        guard let slot = match.slot else { return }
        let remindAt = slot.startTime.addingTimeInterval(-2 * 3600)
        guard remindAt > Date() else { return }
        let place = slot.facility?.name ?? "your game"
        let time = slot.startTime.formatted(date: .omitted, time: .shortened)
        await notifications.scheduleGameReminder(
            id: match.id.uuidString,
            title: "Game in 2 hours",
            body: "\(slot.fieldSize) at \(place) — kicks off \(time).",
            at: remindAt
        )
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
