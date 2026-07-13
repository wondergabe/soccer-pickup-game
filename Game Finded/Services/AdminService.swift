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

    // MARK: - Host applications (admin side)

    func fetchPendingApplications() async throws -> [HostApplication] {
        try await client
            .from("host_applications")
            .select()
            .eq("status", value: "pending")
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    func reviewApplication(id: UUID, approve: Bool) async throws {
        try await client
            .rpc("admin_review_host_application", params: ReviewParams(p_application_id: id, p_approve: approve))
            .execute()
    }

    private struct ReviewParams: Encodable { let p_application_id: UUID; let p_approve: Bool }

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
