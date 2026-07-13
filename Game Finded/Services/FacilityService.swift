//
//  FacilityService.swift
//  Game Finded
//
//  Facility-manager operations: read the facilities you manage, manage their
//  fields and availability rules, add one-off slots, and generate slots from rules.
//

import Foundation
import Supabase

struct FacilityService: FacilityServicing {
    private let client = SupabaseManager.shared.client

    // MARK: - Facilities I manage

    func fetchManagedFacilities() async throws -> [Facility] {
        let userId = try await client.auth.session.user.id
        let rows: [ManagedRow] = try await client
            .from("facility_managers")
            .select("facility:facilities(*)")
            .eq("user_id", value: userId)
            .execute()
            .value
        return rows.compactMap(\.facility)
    }

    // MARK: - Fields

    func fetchFields(facilityId: UUID) async throws -> [Field] {
        try await client
            .from("fields")
            .select()
            .eq("facility_id", value: facilityId)
            .order("name", ascending: true)
            .execute()
            .value
    }

    func createField(facilityId: UUID, name: String, size: String, surface: String?, defaultPrice: Double) async throws {
        try await client
            .from("fields")
            .insert(NewField(facility_id: facilityId, name: name, size: size, surface: surface, default_price: defaultPrice))
            .execute()
    }

    func deleteField(id: UUID) async throws {
        try await client.from("fields").delete().eq("id", value: id).execute()
    }

    // MARK: - Availability rules

    func fetchRules(fieldId: UUID) async throws -> [AvailabilityRule] {
        try await client
            .from("availability_rules")
            .select()
            .eq("field_id", value: fieldId)
            .order("weekday", ascending: true)
            .execute()
            .value
    }

    func createRule(fieldId: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?) async throws {
        try await client
            .from("availability_rules")
            .insert(NewRule(field_id: fieldId, weekday: weekday, start_minute: startMinute,
                            end_minute: endMinute, slot_minutes: slotMinutes, price: price))
            .execute()
    }

    func updateRule(id: UUID, weekday: Int, startMinute: Int, endMinute: Int, slotMinutes: Int, price: Double?, active: Bool) async throws {
        try await client
            .from("availability_rules")
            .update(RuleUpdate(weekday: weekday, start_minute: startMinute, end_minute: endMinute,
                               slot_minutes: slotMinutes, price: price, active: active))
            .eq("id", value: id)
            .execute()
    }

    func deleteRule(id: UUID) async throws {
        try await client.from("availability_rules").delete().eq("id", value: id).execute()
    }

    // MARK: - Blackouts

    func fetchBlackouts(fieldId: UUID) async throws -> [FieldBlackout] {
        try await client
            .from("field_blackouts")
            .select()
            .eq("field_id", value: fieldId)
            .order("starts_at", ascending: true)
            .execute()
            .value
    }

    func createBlackout(fieldId: UUID, start: Date, end: Date, reason: String?) async throws {
        let iso = ISO8601DateFormatter()
        try await client
            .from("field_blackouts")
            .insert(NewBlackout(field_id: fieldId, starts_at: iso.string(from: start),
                                ends_at: iso.string(from: end), reason: reason))
            .execute()
    }

    func deleteBlackout(id: UUID) async throws {
        try await client.from("field_blackouts").delete().eq("id", value: id).execute()
    }

    func fetchFieldSlots(fieldId: UUID) async throws -> [Slot] {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        return try await client
            .from("slots")
            .select("*, facility:facilities(*)")
            .eq("field_id", value: fieldId)
            .gte("start_time", value: nowISO)
            .order("start_time", ascending: true)
            .execute()
            .value
    }

    // MARK: - One-off slots + generation

    func createSlot(facilityId: UUID, fieldId: UUID, size: String, price: Double, start: Date, end: Date) async throws {
        let iso = ISO8601DateFormatter()
        try await client
            .from("slots")
            .insert(NewSlot(
                facility_id: facilityId, field_id: fieldId,
                start_time: iso.string(from: start), end_time: iso.string(from: end),
                field_size: size, base_price: price, status: "open"
            ))
            .execute()
    }

    /// Materializes upcoming slots from active rules; returns how many were created.
    @discardableResult
    func generateSlots(daysAhead: Int = 14) async throws -> Int {
        try await client
            .rpc("generate_slots", params: GenerateParams(days_ahead: daysAhead))
            .execute()
            .value
    }

    /// Upcoming open slots at a facility (what the manager has published).
    func fetchUpcomingSlots(facilityId: UUID) async throws -> [Slot] {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        return try await client
            .from("slots")
            .select("*, facility:facilities(*)")
            .eq("facility_id", value: facilityId)
            .gte("start_time", value: nowISO)
            .order("start_time", ascending: true)
            .execute()
            .value
    }

    // MARK: - Payloads

    private struct ManagedRow: Decodable { let facility: Facility? }
    private struct NewField: Encodable {
        let facility_id: UUID; let name: String; let size: String; let surface: String?; let default_price: Double
    }
    private struct NewRule: Encodable {
        let field_id: UUID; let weekday: Int; let start_minute: Int; let end_minute: Int; let slot_minutes: Int; let price: Double?
    }
    private struct RuleUpdate: Encodable {
        let weekday: Int; let start_minute: Int; let end_minute: Int; let slot_minutes: Int; let price: Double?; let active: Bool
    }
    private struct NewBlackout: Encodable {
        let field_id: UUID; let starts_at: String; let ends_at: String; let reason: String?
    }
    private struct NewSlot: Encodable {
        let facility_id: UUID; let field_id: UUID; let start_time: String; let end_time: String
        let field_size: String; let base_price: Double; let status: String
    }
    private struct GenerateParams: Encodable { let days_ahead: Int }
}
