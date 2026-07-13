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

    private let slotService = SlotService()
    private let matchService = MatchService()
    private let profileService = ProfileService()
    private let statsService = StatsService()

    private var realtimeStarted = false

    func load() async {
        do {
            currentUserId = try? await SupabaseManager.shared.client.auth.session.user.id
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
            Haptics.tap()
            await load()
        } catch {
            Haptics.warning()
            actionError = Self.friendly(error)
        }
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
