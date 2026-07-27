//
//  ReconciliationViewModel.swift
//  Game Finded
//
//  Presentation state for the admin revenue-assurance exception queue.
//

import Foundation
import Observation

@MainActor
@Observable
final class ReconciliationViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    enum Scope: String, CaseIterable {
        case open = "Open"
        case all = "All"
    }

    private(set) var state: LoadState = .loading
    private(set) var findings: [ReconciliationFinding] = []
    var scope: Scope = .open
    var actionError: String?
    private(set) var changingFindingIds: Set<UUID> = []

    private let service: ReconciliationServicing

    init(service: ReconciliationServicing? = nil) {
        // Constructed in the main-actor initializer body so the concrete
        // Supabase service never crosses an isolation boundary as a default arg.
        self.service = service ?? ReconciliationService()
    }

    var visibleFindings: [ReconciliationFinding] {
        scope == .all ? findings : findings.filter { !$0.resolved }
    }

    var unresolvedCount: Int { findings.filter { !$0.resolved }.count }
    var errorCount: Int { findings.filter { !$0.resolved && $0.isError }.count }
    var recoveredCount: Int { findings.filter { $0.kind == "recovered" }.count }

    func load() async {
        state = .loading
        do {
            findings = try await service.fetchFindings()
            state = .loaded
        } catch {
            state = .error("Couldn't load payment reconciliation. Pull to try again.")
        }
    }

    func setResolved(_ resolved: Bool, finding: ReconciliationFinding) async {
        guard !changingFindingIds.contains(finding.id), finding.resolved != resolved else { return }
        changingFindingIds.insert(finding.id)
        defer { changingFindingIds.remove(finding.id) }
        do {
            try await service.setResolved(resolved, findingId: finding.id, note: nil)
            guard let index = findings.firstIndex(where: { $0.id == finding.id }) else { return }
            findings[index].resolved = resolved
        } catch {
            actionError = resolved
                ? "Couldn't resolve this exception. Try again."
                : "Couldn't reopen this exception. Try again."
        }
    }
}
