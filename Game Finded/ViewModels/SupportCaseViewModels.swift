import Foundation
import Observation

@MainActor
@Observable
final class SupportCenterViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var cases: [SupportCase] = []
    private(set) var selectedDetail: SupportCaseDetail?
    private(set) var detailLoading = false
    var actionError: String?

    private let service: SupportServicing

    init(service: SupportServicing? = nil) {
        self.service = service ?? SupportService()
    }

    func load() async {
        state = .loading
        do {
            cases = try await service.fetchMyCases()
            state = .loaded
        } catch {
            state = .error("Couldn't load your support cases. Pull to try again.")
        }
    }

    func loadDetail(caseID: UUID) async {
        detailLoading = true
        defer { detailLoading = false }
        do {
            selectedDetail = try await service.fetchCaseDetail(caseID: caseID)
        } catch {
            actionError = "Couldn't load this case. Try again."
        }
    }

    func send(message: String, caseID: UUID) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            _ = try await service.sendMessage(
                caseID: caseID,
                message: trimmed,
                idempotencyKey: UUID()
            )
            await loadDetail(caseID: caseID)
            return true
        } catch {
            actionError = "Couldn't send your message. Try again."
            return false
        }
    }

    func caseWasCreated(_ supportCase: SupportCase) {
        cases.removeAll { $0.id == supportCase.id }
        cases.insert(supportCase, at: 0)
        state = .loaded
    }
}

@MainActor
@Observable
final class SupportCaseFormViewModel {
    var category: SupportCategory
    var subject = ""
    var details = ""
    var occurredAt: Date?
    var emergencyServicesContacted: Bool?
    private(set) var immediateDanger = false
    private(set) var showsEmergencyGuidance = false
    private(set) var submittedCase: SupportCase?
    private(set) var isSubmitting = false
    var actionError: String?

    let context: SupportCaseContext
    private let service: SupportServicing
    private let idempotencyKey = UUID()

    init(
        context: SupportCaseContext = SupportCaseContext(),
        initialCategory: SupportCategory = .generalQuestion,
        service: SupportServicing? = nil
    ) {
        self.context = context
        self.category = initialCategory
        self.service = service ?? SupportService()
    }

    var canSubmit: Bool {
        !isSubmitting
            && subject.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
            && details.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10
            && (!immediateDanger || !showsEmergencyGuidance)
    }

    func setImmediateDanger(_ value: Bool) {
        immediateDanger = value
        if value {
            showsEmergencyGuidance = true
        }
    }

    func acknowledgeEmergencyGuidance() {
        showsEmergencyGuidance = false
    }

    func submit() async {
        guard canSubmit else {
            if immediateDanger && showsEmergencyGuidance { return }
            actionError = "Add a short subject and enough detail for us to understand what happened."
            return
        }

        isSubmitting = true
        actionError = nil
        defer { isSubmitting = false }
        do {
            submittedCase = try await service.createCase(
                SupportCaseDraft(
                    category: category,
                    subject: subject.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: details.trimmingCharacters(in: .whitespacesAndNewlines),
                    immediateDanger: immediateDanger,
                    occurredAt: occurredAt,
                    emergencyServicesContacted: emergencyServicesContacted,
                    context: context
                ),
                idempotencyKey: idempotencyKey
            )
        } catch {
            actionError = "Couldn't submit your case. Your draft is still here—please try again."
        }
    }
}

@MainActor
@Observable
final class SupportOperationsViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var cases: [SupportOperationsCase] = []
    private(set) var selectedDetail: SupportOperationsCaseDetail?
    private(set) var detailLoading = false
    private(set) var changingCaseIDs: Set<UUID> = []
    var actionError: String?
    var severityFilter: SupportSeverity?

    private let service: SupportServicing

    init(service: SupportServicing? = nil) {
        self.service = service ?? SupportService()
    }

    var visibleCases: [SupportOperationsCase] {
        guard let severityFilter else { return cases }
        return cases.filter { $0.severity == severityFilter }
    }

    var urgentCount: Int {
        cases.filter { $0.severity == .s0 || $0.severity == .s1 }.count
    }

    var overdueCount: Int { cases.filter(\.isOverdue).count }

    func load() async {
        state = .loading
        do {
            cases = try await service.fetchOperationsQueue()
            state = .loaded
        } catch {
            state = .error("Couldn't load the support queue. Verify your operations role and try again.")
        }
    }

    func loadDetail(caseID: UUID) async {
        detailLoading = true
        defer { detailLoading = false }
        do {
            selectedDetail = try await service.fetchOperationsCaseDetail(caseID: caseID)
        } catch {
            actionError = "Couldn't load the private case timeline."
        }
    }

    func perform(_ action: SupportCaseOperation, on supportCase: SupportOperationsCase) async {
        guard !changingCaseIDs.contains(supportCase.id) else { return }
        changingCaseIDs.insert(supportCase.id)
        defer { changingCaseIDs.remove(supportCase.id) }
        do {
            let updated = try await service.performOperation(caseID: supportCase.id, action: action)
            guard let index = cases.firstIndex(where: { $0.id == updated.id }) else {
                cases.insert(updated, at: 0)
                return
            }
            cases[index] = updated
            if selectedDetail?.case.id == updated.id {
                selectedDetail = try? await service.fetchOperationsCaseDetail(caseID: updated.id)
            }
        } catch {
            actionError = "That case update wasn't saved. Try again."
        }
    }
}
