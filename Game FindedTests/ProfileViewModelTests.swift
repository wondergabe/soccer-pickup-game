//
//  ProfileViewModelTests.swift
//  Game FindedTests
//
//  Unit tests for ProfileViewModel against recording mocks (no network).
//

import Testing
import Foundation
@testable import Game_Finded

@MainActor
struct ProfileViewModelTests {

    // MARK: Happy path

    @Test func loadNonHostNoApplication_showsApplyAndLoaded() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(nil)

        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())
        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.profile != nil)
        #expect(vm.isHost == false)
        #expect(vm.canApplyToHost == true)
        #expect(vm.applyButtonTitle == "Become a host")
        #expect(profiles.fetchMyHostApplicationCallCount == 1)
    }

    // MARK: Error path

    @Test func loadProfileFailure_setsErrorState() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .failure(TestError.notStubbed)
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())

        await vm.load()

        #expect(vm.profile == nil)
        if case .error = vm.state {} else {
            Issue.record("Expected .error, got \(vm.state)")
        }
    }

    // MARK: Host user

    @Test func hostUser_doesNotFetchApplicationAndCannotApply() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: true))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())

        await vm.load()

        #expect(vm.isHost == true)
        #expect(vm.canApplyToHost == false)
        #expect(vm.hostApplication == nil)
        #expect(profiles.fetchMyHostApplicationCallCount == 0)   // skipped for hosts
    }

    // MARK: Application states

    @Test func pendingApplication_waitsForReview() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(Fixtures.application(status: "pending"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())

        await vm.load()

        #expect(vm.hasPendingApplication == true)
        #expect(vm.canApplyToHost == false)
        #expect(vm.applyButtonTitle == "Host application pending")
    }

    @Test func rejectedApplication_offersReapply() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(Fixtures.application(status: "rejected"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())

        await vm.load()

        #expect(vm.canApplyToHost == true)
        #expect(vm.applyButtonTitle == "Re-apply to host")
    }

    // MARK: Post-edit update (no reload / no extra fetch)

    @Test func profileWasUpdated_reflectsWithoutRefetch() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(displayName: "Old"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())
        await vm.load()

        let updated = Fixtures.profile(displayName: "New")
        vm.profileWasUpdated(updated)

        #expect(vm.profile?.displayName == "New")
        #expect(profiles.fetchMyProfileCallCount == 1)   // not re-fetched
    }

    // MARK: Submitting a host application

    @Test func submitApplication_success_recordsDraftAndReloads() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(nil)
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())
        await vm.load()

        // Submission creates a pending application; approval happens separately.
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(Fixtures.application(status: "pending"))
        let ok = await vm.submitHostApplication(Fixtures.hostDraft())

        #expect(ok == true)
        #expect(vm.actionError == nil)
        #expect(profiles.applyToHostDrafts.count == 1)
        #expect(profiles.applyToHostDrafts.first?.frequency == .weekly)
        #expect(vm.isHost == false)
        #expect(vm.hasPendingApplication == true)
        #expect(vm.canApplyToHost == false)
        #expect(profiles.fetchMyProfileCallCount == 2)
    }

    @Test func submitApplication_failure_surfacesActionError() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())
        await vm.load()

        profiles.mutationError = TestError.notStubbed
        let ok = await vm.submitHostApplication(Fixtures.hostDraft())

        #expect(ok == false)
        #expect(vm.actionError != nil)
        #expect(profiles.applyToHostDrafts.isEmpty)
    }

    // MARK: Facility section gating

    @Test func managesFacilities_trueWhenManagedNonEmpty() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile())
        let facilities = MockFacilityAdminService()
        facilities.managedResult = .success([Fixtures.facility(name: "Castle Rock Indoor")])
        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)

        await vm.load()

        #expect(vm.managesFacilities == true)
        #expect(vm.managedFacilities.count == 1)
        #expect(vm.facilityRowTitle == "Castle Rock Indoor")   // single → names the venue
    }

    @Test func managesFacilities_falseWhenNone() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile())
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityAdminService())

        await vm.load()

        #expect(vm.managesFacilities == false)
        #expect(vm.facilityRowTitle == "Facility Dashboards (0)")
    }

    @Test func facilityReadFailure_stillLoadsProfile() async {
        // The managed-facilities read is best-effort: its failure must not fail
        // the Profile screen.
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile())
        let facilities = MockFacilityAdminService()
        facilities.managedResult = .failure(TestError.notStubbed)
        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)

        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.managesFacilities == false)
    }

    @Test func multipleFacilities_countsInRowTitle() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile())
        let facilities = MockFacilityAdminService()
        facilities.managedResult = .success([Fixtures.facility(name: "A"), Fixtures.facility(name: "B")])
        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)

        await vm.load()

        #expect(vm.facilityRowTitle == "Facility Dashboards (2)")
    }
}
