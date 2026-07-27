//
//  ReconciliationService.swift
//  Game Finded
//
//  Supabase-backed implementation of the admin reconciliation queue.
//

import Foundation
import Supabase

struct ReconciliationService: ReconciliationServicing {
    private let client = SupabaseManager.shared.client

    func fetchFindings() async throws -> [ReconciliationFinding] {
        try await client
            .from("reconciliation_log")
            .select("""
                id, run_date, kind, severity,
                stripe_amount_cents, ledger_amount_cents,
                detail, resolved, resolution_note, created_at, last_seen_at
                """)
            .order("resolved", ascending: true)
            .order("run_date", ascending: false)
            .order("created_at", ascending: false)
            .limit(200)
            .execute()
            .value
    }

    func setResolved(_ resolved: Bool, findingId: UUID, note: String?) async throws {
        try await client
            .rpc("resolve_reconciliation_finding", params: ResolveParams(
                p_finding_id: findingId,
                p_resolved: resolved,
                p_note: note
            ))
            .execute()
    }

    private struct ResolveParams: Encodable {
        let p_finding_id: UUID
        let p_resolved: Bool
        let p_note: String?
    }
}
