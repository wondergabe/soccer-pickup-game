import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct SupportCaseViewModelTests {
    @Test func taxonomyIncludesEveryLaunchServiceAndSafetyCategory() {
        let expected = Set([
            "payment_failed",
            "duplicate_or_unrecognized_charge",
            "refund_missing",
            "game_cancelled",
            "facility_closed_or_inaccessible",
            "incorrect_location_or_field",
            "host_absent_or_late",
            "cannot_find_game",
            "roster_or_waitlist_error",
            "calendar_or_notification_issue",
            "account_access",
            "privacy_or_deletion",
            "app_defect",
            "other_service",
            "harassment_or_bullying",
            "discrimination_or_hate",
            "threat_or_violence",
            "dangerous_or_reckless_play",
            "sexual_misconduct",
            "stalking_or_unwanted_contact",
            "fraud_or_impersonation",
            "suspected_underage_participant",
            "unsafe_facility_condition",
            "injury_or_medical_event",
            "weapons_drugs_or_prohibited_conduct",
            "other_safety",
        ])

        #expect(Set(SupportCategory.allCases.map(\.rawValue)) == expected)
        #expect(SupportCategory.paymentFailed.kind == .service)
        #expect(SupportCategory.threatOrViolence.kind == .safety)
        #expect(SupportCategory.injuryOrMedicalEvent.suggestedSeverity == .s0)
        #expect(SupportCategory.facilityClosed.suggestedSeverity == .s1)
        #expect(SupportCategory.generalQuestion.suggestedSeverity == .s4)
    }

    @Test func matchContextCapturesGameFacilityAndBookingState() {
        let matchID = UUID()
        let facilityID = UUID()
        let match = Fixtures.match(
            id: matchID,
            confirmedUser: UUID(),
            facilityId: facilityID
        )

        let context = SupportCaseContext.match(match, currentUserID: match.reservations.last?.playerId)

        #expect(context.matchID == matchID)
        #expect(context.facilityID == facilityID)
        #expect(context.bookingStatus == "confirmed")
        #expect(context.sourceSurface == .gameDetail)
    }

    @Test func paymentContextCapturesPaymentWithoutSensitiveCardData() {
        let payment = Fixtures.paymentRecord(status: "succeeded")

        let context = SupportCaseContext.payment(payment)

        #expect(context.paymentID == payment.id)
        #expect(context.paymentDisplay == "\(payment.facilityName) · \(payment.statusLabel)")
        #expect(context.sourceSurface == .paymentHistory)
    }

    @Test func immediateDangerRequiresEmergencyGuidanceBeforeSubmission() async {
        let service = MockSupportService()
        service.createResult = .success(.fixture())
        let viewModel = SupportCaseFormViewModel(service: service)
        viewModel.category = .threatOrViolence
        viewModel.subject = "Immediate concern"
        viewModel.details = "There is an active threat at the field."
        viewModel.setImmediateDanger(true)

        await viewModel.submit()

        #expect(service.createCalls.isEmpty)
        #expect(viewModel.showsEmergencyGuidance)
    }

    @Test func submissionPreservesContextAndUsesStableIdempotencyKeyAcrossRetry() async {
        let service = MockSupportService()
        service.createResult = .failure(TestError.notStubbed)
        let context = SupportCaseContext(
            matchID: UUID(),
            facilityID: UUID(),
            bookingStatus: "confirmed",
            sourceSurface: .myGames
        )
        let viewModel = SupportCaseFormViewModel(context: context, service: service)
        viewModel.category = .hostAbsent
        viewModel.subject = "Host is not here"
        viewModel.details = "Kickoff has passed and the host has not arrived."

        await viewModel.submit()
        service.createResult = .success(.fixture())
        await viewModel.submit()

        #expect(service.createCalls.count == 2)
        #expect(service.createCalls[0].idempotencyKey == service.createCalls[1].idempotencyKey)
        #expect(service.createCalls[1].draft.context == context)
        #expect(viewModel.submittedCase?.caseNumber == "KR-260726-0001")
    }

    @Test func supportCenterLoadsHistoryAndRequesterSafeDetail() async {
        let supportCase = SupportCase.fixture()
        let event = SupportCaseEvent(
            id: UUID(),
            type: .userVisibleMessage,
            message: "We are checking with the facility.",
            createdAt: Date()
        )
        let service = MockSupportService()
        service.casesResult = .success([supportCase])
        service.detailResult = .success(SupportCaseDetail(case: supportCase, events: [event]))
        let viewModel = SupportCenterViewModel(service: service)

        await viewModel.load()
        await viewModel.loadDetail(caseID: supportCase.id)

        #expect(viewModel.cases == [supportCase])
        #expect(viewModel.selectedDetail?.events == [event])
        #expect(service.detailCaseIDs == [supportCase.id])
    }

    @Test func operationsUpdateReplacesCaseAndRecordsAction() async {
        let original = SupportOperationsCase.fixture(status: .new)
        let updated = SupportOperationsCase.fixture(id: original.id, status: .inProgress)
        let service = MockSupportService()
        service.operationsResult = .success([original])
        service.operationResult = .success(updated)
        let viewModel = SupportOperationsViewModel(service: service)
        await viewModel.load()

        await viewModel.perform(.setStatus(.inProgress), on: original)

        #expect(viewModel.cases == [updated])
        #expect(service.operationCalls.count == 1)
    }

    @Test func operationsDetailIncludesPrivateTimelineThroughProtectedContract() async {
        let supportCase = SupportOperationsCase.fixture()
        let event = SupportOperationsEvent(
            id: UUID(),
            eventType: "internal_note",
            visibility: "internal",
            actorRole: "support_agent",
            message: "Facility callback pending.",
            oldValue: nil,
            newValue: nil,
            createdAt: Date()
        )
        let service = MockSupportService()
        service.operationsDetailResult = .success(
            SupportOperationsCaseDetail(case: supportCase, events: [event])
        )
        let viewModel = SupportOperationsViewModel(service: service)

        await viewModel.loadDetail(caseID: supportCase.id)

        #expect(viewModel.selectedDetail?.events == [event])
        #expect(service.operationsDetailCaseIDs == [supportCase.id])
    }
}

private extension SupportCase {
    static func fixture(
        id: UUID = UUID(),
        status: SupportCaseStatus = .new
    ) -> SupportCase {
        SupportCase(
            id: id,
            caseNumber: "KR-260726-0001",
            category: .hostAbsent,
            status: status,
            subject: "Host is not here",
            matchID: UUID(),
            facilityID: UUID(),
            paymentID: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            resolvedAt: nil,
            userVisibleResolution: nil
        )
    }
}

private extension SupportOperationsCase {
    static func fixture(
        id: UUID = UUID(),
        status: SupportCaseStatus = .new
    ) -> SupportOperationsCase {
        SupportOperationsCase(
            id: id,
            caseNumber: "KR-260726-0001",
            requesterID: UUID(),
            category: .hostAbsent,
            severity: .s1,
            status: status,
            subject: "Host is not here",
            description: "Kickoff has passed and the host has not arrived.",
            matchID: UUID(),
            facilityID: UUID(),
            paymentID: nil,
            assignedTeam: "game_day",
            assignedUserID: nil,
            escalationLevel: 0,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            firstResponseDueAt: Date(timeIntervalSince1970: 1_700_000_900),
            resolutionDueAt: nil,
            resolvedAt: nil
        )
    }
}
