//
//  SlotService.swift
//  Game Finded
//
//  A thin wrapper around the Supabase Postgrest queries for field slots. Keeping
//  the query in one place means views/view models never touch the SDK directly.
//

import Foundation
import Supabase

struct SlotService: SlotServicing {
    private let client = SupabaseManager.shared.client

    /// Fetches open slots starting from now onward, soonest first, with each
    /// slot's facility embedded in a single request.
    func fetchOpenSlots() async throws -> [Slot] {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        return try await client
            .from("slots")
            .select("*, facility:facilities(*)")
            .eq("status", value: "open")
            .gte("start_time", value: nowISO)
            .order("start_time", ascending: true)
            .execute()
            .value
    }
}
