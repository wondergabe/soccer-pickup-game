//
//  SafetyViewModelTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct SafetyViewModelTests {
    @Test func reportTaxonomyCoversEverySupportedSubject() {
        for subject in SafetySubjectType.allCases {
            #expect(!SafetyReportCategory.available(for: subject).isEmpty)
        }
        #expect(SafetyReportCategory.threatOrViolence.prompt.contains("happened"))
        #expect(CommunityStandard.allCases.count >= 12)
    }

    @Test func immediateDangerShowsEmergencyGuidanceBeforeNetworkSubmission() async {
        let service = MockSafetyService()
        let viewModel = SafetyReportViewModel(
            context: .user(userID: UUID(), displayName: "Sam", matchID: UUID()),
            service: service
        )
        viewModel.category = .threatOrViolence
        viewModel.narrative = "There is an active threat at the field right now."
        viewModel.immediateDanger = true

        await viewModel.submit()

        #expect(service.submitCalls.isEmpty)
        #expect(viewModel.showsEmergencyGuidance)
        #expect(SafetyCopy.emergencyGuidance.contains("does not contact emergency responders"))
    }

    @Test func reportRetryUsesStableIdempotencyKeyAndPreservesBlockChoice() async {
        let subjectID = UUID()
        let service = MockSafetyService()
        service.submitResult = .failure(TestError.notStubbed)
        let viewModel = SafetyReportViewModel(
            context: .user(userID: subjectID, displayName: "Sam", matchID: UUID()),
            service: service
        )
        viewModel.category = .harassment
        viewModel.narrative = "The player repeatedly contacted me after I asked them to stop."
        viewModel.shouldBlockSubject = true

        await viewModel.submit()
        service.submitResult = .success(.fixture())
        await viewModel.submit()

        #expect(service.submitCalls.count == 2)
        #expect(service.submitCalls[0].idempotencyKey == service.submitCalls[1].idempotencyKey)
        #expect(service.submitCalls[1].draft.shouldBlockSubject)
        #expect(service.submitCalls[1].draft.subjectID == subjectID)
        #expect(viewModel.receipt?.caseNumber == "KR-SAFE-260726-0001")
    }

    @Test func reviewStepValidatesWithoutSubmitting() {
        let service = MockSafetyService()
        let viewModel = SafetyReportViewModel(
            context: .game(Fixtures.match()),
            service: service
        )
        viewModel.category = .unsafeOrganization
        viewModel.narrative = "The game was organized above the field's safe capacity."

        #expect(viewModel.prepareForReview())
        #expect(service.submitCalls.isEmpty)
    }

    @Test func safetyCenterLoadsAndRecordsBlockThenUnblock() async {
        let blockedID = UUID()
        let block = UserBlock(
            blockedUserID: blockedID,
            displayName: "Blocked player",
            avatarPreset: nil,
            createdAt: Date()
        )
        let service = MockSafetyService()
        service.blockResult = .success(block)
        let viewModel = SafetyCenterViewModel(service: service)
        await viewModel.load()

        await viewModel.block(userID: blockedID, source: .direct)
        await viewModel.unblock(userID: blockedID)

        #expect(service.blockCalls.map(\.userID) == [blockedID])
        #expect(service.unblockCalls == [blockedID])
        #expect(viewModel.blocks.isEmpty)
    }

    @Test func gamesViewModelLoadsBlockerOwnedDiscoveryBoundaries() async {
        let blockedID = UUID()
        let service = MockSafetyService()
        service.blocksResult = .success([
            UserBlock(
                blockedUserID: blockedID,
                displayName: nil,
                avatarPreset: nil,
                createdAt: Date()
            )
        ])
        let viewModel = GamesViewModel(safetyService: service)

        await viewModel.loadSafetyBoundaries()

        #expect(viewModel.blockedUserIds == [blockedID])
        #expect(viewModel.isBlocked(blockedID))
    }

    @Test func personalBlockHidesFutureHostedDiscoveryButPreservesJoinedGame() {
        let currentUserID = UUID()
        let blockedHostID = UUID()
        var hidden = Fixtures.match(startInHours: 48)
        hidden = Match(
            id: hidden.id,
            slotId: hidden.slotId,
            hostId: blockedHostID,
            skillLevel: hidden.skillLevel,
            genderMix: hidden.genderMix,
            playerCap: hidden.playerCap,
            minPlayers: hidden.minPlayers,
            description: hidden.description,
            status: hidden.status,
            slot: hidden.slot,
            reservations: hidden.reservations
        )
        var joined = Fixtures.match(startInHours: 72, confirmedUser: currentUserID, basePrice: 180)
        joined = Match(
            id: joined.id,
            slotId: joined.slotId,
            hostId: blockedHostID,
            skillLevel: joined.skillLevel,
            genderMix: joined.genderMix,
            playerCap: joined.playerCap,
            minPlayers: joined.minPlayers,
            description: joined.description,
            status: joined.status,
            slot: joined.slot,
            reservations: joined.reservations
        )

        let visible = SafetyVisibility.discoveryMatches(
            [hidden, joined],
            currentUserID: currentUserID,
            blockedUserIDs: [blockedHostID]
        )

        #expect(visible.map(\.id) == [joined.id])
        #expect(SafetyVisibility.hasSharedGameConflict(
            joined,
            currentUserID: currentUserID,
            blockedUserIDs: [blockedHostID]
        ))
    }

    @Test func interimModerationActionRequiresExpirationOrReviewDate() {
        let invalid = ModerationActionDraft(
            type: .temporarySuspension,
            scope: .account,
            reasonCode: "credible_threat_review",
            internalRationale: "Temporary hold while the severe report is investigated.",
            userVisibleReason: "Your account is temporarily restricted while we review a safety concern.",
            isInterim: true,
            endsAt: nil,
            reviewAt: nil
        )
        let valid = ModerationActionDraft(
            type: .temporarySuspension,
            scope: .account,
            reasonCode: "credible_threat_review",
            internalRationale: invalid.internalRationale,
            userVisibleReason: invalid.userVisibleReason,
            isInterim: true,
            endsAt: Date().addingTimeInterval(86_400),
            reviewAt: nil
        )

        #expect(invalid.validationError != nil)
        #expect(valid.validationError == nil)
    }

    @Test func moderatorCannotLoadQueueWithoutServerGrantedAccess() async {
        let service = MockSafetyService()
        service.moderatorAccessResult = .success(false)
        let viewModel = ModerationViewModel(service: service)

        await viewModel.load()

        #expect(viewModel.state == .unauthorized)
    }

    @Test func authorizedModeratorCanClaimReportOwnership() async {
        let report = ModerationReport(
            id: UUID(),
            caseNumber: "KR-260726-000042",
            subjectType: .user,
            subjectID: UUID(),
            matchID: UUID(),
            category: .harassment,
            normalizedCategory: nil,
            description: "A sufficiently detailed statement for moderation review.",
            immediateDanger: false,
            status: .submitted,
            severity: .s2,
            createdAt: Date(),
            assignedModeratorID: nil
        )
        let service = MockSafetyService()
        service.moderatorAccessResult = .success(true)
        service.queueResult = .success([report])
        let viewModel = ModerationViewModel(service: service)

        await viewModel.load()
        await viewModel.claim(report)

        #expect(service.claimCalls == [report.id])
    }

    @Test func moderationRetryUsesStableIdempotencyKey() async {
        let report = ModerationReport(
            id: UUID(),
            caseNumber: "KR-260726-000043",
            subjectType: .user,
            subjectID: UUID(),
            matchID: UUID(),
            category: .harassment,
            normalizedCategory: nil,
            description: "A sufficiently detailed statement for moderation review.",
            immediateDanger: false,
            status: .triage,
            severity: .s2,
            createdAt: Date(),
            assignedModeratorID: UUID()
        )
        let draft = ModerationActionDraft(
            type: .warning,
            scope: .social,
            reasonCode: "substantiated_harassment",
            internalRationale: "Available evidence supports a proportionate warning.",
            userVisibleReason: "Your account received a Community Standards warning.",
            isInterim: false,
            endsAt: nil,
            reviewAt: nil
        )
        let service = MockSafetyService()
        service.actionResult = .failure(TestError.notStubbed)
        let viewModel = ModerationViewModel(service: service)

        await viewModel.apply(draft, to: report)
        service.actionResult = .success(ModerationAction(
            id: UUID(),
            reportID: report.id,
            subjectUserID: report.subjectID,
            facilityID: nil,
            type: .warning,
            scope: .social,
            startsAt: Date(),
            endsAt: nil,
            reviewAt: nil,
            userVisibleReason: draft.userVisibleReason,
            status: .active,
            appealDeadline: nil
        ))
        await viewModel.apply(draft, to: report)

        #expect(service.actionCalls.count == 2)
        #expect(service.actionCalls[0].idempotencyKey == service.actionCalls[1].idempotencyKey)
    }

    @Test func materialActionAppealUsesStableIdempotencyKey() async {
        let actionID = UUID()
        let service = MockSafetyService()
        service.appealResult = .failure(TestError.notStubbed)
        let viewModel = SafetyCenterViewModel(service: service)

        await viewModel.submitAppeal(
            actionID: actionID,
            statement: "I have additional game context that was not considered."
        )
        service.appealResult = .success(.fixture(actionID: actionID))
        await viewModel.submitAppeal(
            actionID: actionID,
            statement: "I have additional game context that was not considered."
        )

        #expect(service.appealCalls.count == 2)
        #expect(service.appealCalls[0].idempotencyKey == service.appealCalls[1].idempotencyKey)
        #expect(viewModel.lastAppeal?.actionID == actionID)
    }

    @Test func safetyNotificationTextIsNeutral() {
        #expect(SafetyNotificationCopy.reportUpdate.body == "There is an update to your kickr safety report.")
        #expect(!SafetyNotificationCopy.accountUpdate.body.localizedCaseInsensitiveContains("harassment"))
        #expect(!SafetyNotificationCopy.accountUpdate.body.localizedCaseInsensitiveContains("reporter"))
    }
}

private extension SafetyReportReceipt {
    static func fixture() -> SafetyReportReceipt {
        SafetyReportReceipt(
            id: UUID(),
            caseNumber: "KR-SAFE-260726-0001",
            status: .submitted,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

private extension ModerationAppeal {
    static func fixture(actionID: UUID) -> ModerationAppeal {
        ModerationAppeal(
            id: UUID(),
            actionID: actionID,
            status: .submitted,
            submittedAt: Date(),
            decisionAt: nil,
            userVisibleDecision: nil
        )
    }
}
