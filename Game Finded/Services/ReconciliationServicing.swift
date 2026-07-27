//
//  ReconciliationServicing.swift
//  Game Finded
//
//  Admin-only revenue assurance contract. The server remains authoritative:
//  Supabase RLS limits reads to administrators and the resolve RPC limits writes
//  to resolution metadata only.
//

import Foundation

protocol ReconciliationServicing {
    func fetchFindings() async throws -> [ReconciliationFinding]
    func setResolved(_ resolved: Bool, findingId: UUID, note: String?) async throws
}
