//
//  FieldManageViewModel.swift
//  Game Finded
//
//  Drives one field's management: recurring availability rules (add/edit/delete),
//  blackouts (add/delete), one-off slots, and the field's upcoming bookings.
//

import Foundation
import Observation

@MainActor
@Observable
final class FieldManageViewModel {
    enum LoadState: Equatable { case loading, loaded, error(String) }

    let field: Field

    private(set) var state: LoadState = .loading
    private(set) var rules: [AvailabilityRule] = []
    private(set) var blackouts: [FieldBlackout] = []
    private(set) var slots: [Slot] = []
    var actionError: String?

    private let service: FacilityServicing

    init(field: Field, service: FacilityServicing = FacilityService()) {
        self.field = field
        self.service = service
    }

    func load() async {
        state = .loading
        do {
            rules = try await service.fetchRules(fieldId: field.id)
            blackouts = (try? await service.fetchBlackouts(fieldId: field.id)) ?? []
            slots = (try? await service.fetchFieldSlots(fieldId: field.id)) ?? []
            state = .loaded
        } catch {
            state = .error("Couldn't load this field.")
        }
    }

    // MARK: - Rules

    func addRule(weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?) async {
        await perform("Couldn't add availability.") {
            try await self.service.createRule(fieldId: self.field.id, weekday: weekday,
                                              startMinute: startMinute, endMinute: endMinute,
                                              slotMinutes: slotMinutes, price: price)
        }
    }

    func updateRule(id: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?, active: Bool) async {
        await perform("Couldn't update availability.") {
            try await self.service.updateRule(id: id, weekday: weekday, startMinute: startMinute,
                                              endMinute: endMinute, slotMinutes: slotMinutes, price: price, active: active)
        }
    }

    func deleteRule(_ rule: AvailabilityRule) async {
        await perform("Couldn't delete availability.") {
            try await self.service.deleteRule(id: rule.id)
        }
    }

    // MARK: - Blackouts

    func addBlackout(start: Date, end: Date, reason: String?) async {
        await perform("Couldn't add the blackout.") {
            try await self.service.createBlackout(fieldId: self.field.id, start: start, end: end, reason: reason)
        }
    }

    func deleteBlackout(_ blackout: FieldBlackout) async {
        await perform("Couldn't delete the blackout.") {
            try await self.service.deleteBlackout(id: blackout.id)
        }
    }

    // MARK: - One-off slot

    func addSlot(start: Date, durationMinutes: Int) async {
        let end = start.addingTimeInterval(Double(durationMinutes) * 60)
        await perform("Couldn't add the slot.") {
            try await self.service.createSlot(facilityId: self.field.facilityId, fieldId: self.field.id,
                                             size: self.field.size, price: self.field.defaultPrice, start: start, end: end)
        }
    }

    /// Runs a mutating action then reloads, surfacing a friendly error on failure.
    private func perform(_ failureMessage: String, _ action: @escaping () async throws -> Void) async {
        do {
            try await action()
            Haptics.success()
            await load()
        } catch {
            actionError = failureMessage
            Haptics.warning()
        }
    }
}
