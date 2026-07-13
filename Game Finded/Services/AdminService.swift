//
//  AdminService.swift
//  Game Finded
//
//  Owner/admin tools. Role grants for OTHER users go through admin-only database
//  functions (which verify the caller is an admin) since RLS blocks editing other
//  people's profiles / memberships directly.
//

import Foundation
import Supabase

struct AdminService {
    private let client = SupabaseManager.shared.client

    func setHost(email: String, isHost: Bool) async throws {
        try await client
            .rpc("admin_set_host", params: SetHostParams(p_email: email, p_value: isHost))
            .execute()
    }

    func createFacility(name: String, city: String, address: String) async throws {
        try await client
            .rpc("admin_create_facility", params: CreateFacilityParams(p_name: name, p_city: city, p_address: address))
            .execute()
    }

    func addManager(email: String, facilityId: UUID) async throws {
        try await client
            .rpc("admin_add_manager", params: AddManagerParams(p_email: email, p_facility_id: facilityId))
            .execute()
    }

    func fetchAllFacilities() async throws -> [Facility] {
        try await client
            .from("facilities")
            .select()
            .order("name", ascending: true)
            .execute()
            .value
    }

    private struct SetHostParams: Encodable { let p_email: String; let p_value: Bool }
    private struct CreateFacilityParams: Encodable { let p_name: String; let p_city: String; let p_address: String }
    private struct AddManagerParams: Encodable { let p_email: String; let p_facility_id: UUID }
}
