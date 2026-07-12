//
//  GamesViewModel.swift
//  Game Finded
//
//  Drives the Games tab: loads open slots (to host) and hosted games (to join),
//  and performs host / join / leave actions. The roster cap is enforced in the
//  database; here we just surface friendly messages when an action is rejected.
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
    private(set) var openSlots: [Slot] = []
    private(set) var matches: [Match] = []
    private(set) var currentUserId: UUID?

    /// One-off error from a host/join/leave action, shown as an alert.
    var actionError: String?

    private let slotService = SlotService()
    private let matchService = MatchService()

    func load() async {
        do {
            currentUserId = try? await SupabaseManager.shared.client.auth.session.user.id
            async let slots = slotService.fetchOpenSlots()
            async let matches = matchService.fetchOpenMatches()
            self.openSlots = try await slots
            self.matches = try await matches
            state = .loaded
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    func host(slot: Slot, skillLevel: String, genderMix: String, playerCap: Int) async {
        do {
            try await matchService.hostMatch(
                slotId: slot.id,
                skillLevel: skillLevel,
                genderMix: genderMix,
                playerCap: playerCap
            )
            await load()
        } catch {
            actionError = Self.friendly(error)
        }
    }

    func toggleJoin(_ match: Match) async {
        do {
            if match.isJoined(by: currentUserId) {
                try await matchService.leave(matchId: match.id)
            } else {
                try await matchService.join(matchId: match.id)
            }
            await load()
        } catch {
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
        return message.isEmpty ? "Something went wrong. Please try again." : message
    }
}
