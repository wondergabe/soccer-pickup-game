//
//  SlotServicing.swift
//  Game Finded
//
//  Contract for reading open field slots.
//

import Foundation

protocol SlotServicing {
    /// Open, upcoming slots with their facility, soonest first.
    func fetchOpenSlots() async throws -> [Slot]
}
