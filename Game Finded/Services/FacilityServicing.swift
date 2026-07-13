//
//  FacilityServicing.swift
//  Game Finded
//
//  Contract for facility-manager operations: fields, availability rules, one-off
//  slots, slot generation, and reads. ViewModels depend on this protocol.
//

import Foundation

protocol FacilityServicing {
    /// Facilities the signed-in user manages.
    func fetchManagedFacilities() async throws -> [Facility]

    func fetchFields(facilityId: UUID) async throws -> [Field]
    func createField(facilityId: UUID, name: String, size: String, surface: String?, defaultPrice: Double) async throws
    func deleteField(id: UUID) async throws

    func fetchRules(fieldId: UUID) async throws -> [AvailabilityRule]
    func createRule(fieldId: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?) async throws
    func updateRule(id: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?, active: Bool) async throws
    func deleteRule(id: UUID) async throws

    func fetchBlackouts(fieldId: UUID) async throws -> [FieldBlackout]
    func createBlackout(fieldId: UUID, start: Date, end: Date, reason: String?) async throws
    func deleteBlackout(id: UUID) async throws

    func createSlot(facilityId: UUID, fieldId: UUID, size: String, price: Double, start: Date, end: Date) async throws
    /// Materializes upcoming slots from active rules; returns how many were created.
    func generateSlots(daysAhead: Int) async throws -> Int
    func fetchUpcomingSlots(facilityId: UUID) async throws -> [Slot]
    /// Upcoming slots for one field (the field's bookings view).
    func fetchFieldSlots(fieldId: UUID) async throws -> [Slot]
}
