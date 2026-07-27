//
//  FacilityManagerApprovalsViewModelTests.swift
//  Game FindedTests
//

import Foundation
import Testing
@testable import Game_Finded

@MainActor
struct FacilityManagerApprovalsViewModelTests {
    @Test func load_readsEveryApprovedAssignmentFromSupabaseService() async {
        let facility = Fixtures.facility(name: "Castle Rock Indoor")
        let assignment = FacilityManagerAssignment(
            facilityId: facility.id,
            facilityName: facility.name,
            userId: UUID(),
            email: "manager@example.com",
            displayName: "Morgan",
            role: "manager"
        )
        let service = MockFacilityAdminService()
        service.managedResult = .success([facility])
        service.managerAssignmentsResult = .success([assignment])
        let viewModel = FacilityManagerApprovalsViewModel(
            facilities: [facility],
            service: service
        )

        await viewModel.load()

        #expect(viewModel.state == .loaded)
        #expect(viewModel.assignments == [assignment])
        #expect(service.managerAssignmentsCallCount == 1)
    }

    @Test func approve_normalizesEmail_recordsOneFacilityAndRefreshes() async {
        let facility = Fixtures.facility(name: "Castle Rock Indoor")
        let approved = FacilityManagerAssignment(
            facilityId: facility.id,
            facilityName: facility.name,
            userId: UUID(),
            email: "manager@example.com",
            displayName: nil,
            role: "manager"
        )
        let service = MockFacilityAdminService()
        service.managedResult = .success([facility])
        let viewModel = FacilityManagerApprovalsViewModel(
            facilities: [facility],
            service: service
        )
        await viewModel.load()
        service.managerAssignmentsResult = .success([approved])
        viewModel.email = "  Manager@Example.COM "

        let result = await viewModel.approve()

        #expect(result == true)
        #expect(service.managerApprovalCalls.count == 1)
        #expect(service.managerApprovalCalls.first?.email == "manager@example.com")
        #expect(service.managerApprovalCalls.first?.facilityId == facility.id)
        #expect(service.managerAssignmentsCallCount == 2)
        #expect(viewModel.assignments == [approved])
        #expect(viewModel.email.isEmpty)
        #expect(viewModel.successMessage != nil)
    }

    @Test func approve_invalidInputDoesNotCallMutation() async {
        let service = MockFacilityAdminService()
        let facility = Fixtures.facility()
        service.managedResult = .success([facility])
        let viewModel = FacilityManagerApprovalsViewModel(
            facilities: [facility],
            service: service
        )
        viewModel.email = "not-an-email"

        let result = await viewModel.approve()

        #expect(result == false)
        #expect(service.managerApprovalCalls.isEmpty)
        #expect(viewModel.actionError != nil)
    }

    @Test func approve_failurePreservesFormAndExistingAssignments() async {
        let facility = Fixtures.facility()
        let existing = FacilityManagerAssignment(
            facilityId: facility.id,
            facilityName: facility.name,
            userId: UUID(),
            email: "existing@example.com",
            displayName: "Existing Manager",
            role: "manager"
        )
        let service = MockFacilityAdminService()
        service.managedResult = .success([facility])
        service.managerAssignmentsResult = .success([existing])
        service.managerApprovalError = TestError.notStubbed
        let viewModel = FacilityManagerApprovalsViewModel(
            facilities: [facility],
            service: service
        )
        await viewModel.load()
        viewModel.email = "new@example.com"

        let result = await viewModel.approve()

        #expect(result == false)
        #expect(viewModel.email == "new@example.com")
        #expect(viewModel.assignments == [existing])
        #expect(viewModel.actionError != nil)
        #expect(viewModel.isApproving == false)
    }
}
