//
//  GamesViewModel.swift
//  Game Finded
//
//  Drives the Games tab: loads open field slots and exposes a simple state the
//  view can switch on.
//

import Foundation
import Observation

@MainActor
@Observable
final class GamesViewModel {

    enum LoadState {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var slots: [Slot] = []

    private let service = SlotService()

    func load() async {
        do {
            slots = try await service.fetchOpenSlots()
            state = .loaded
        } catch {
            state = .error(error.localizedDescription)
        }
    }
}
