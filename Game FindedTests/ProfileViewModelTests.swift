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
        let facilities = MockFacilityService()
        facilities.managedResult = .success([])

        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)
        await vm.load()

        #expect(vm.state == .loaded)
        #expect(vm.profile != nil)
        #expect(vm.isHost == false)
        #expect(vm.managesFacility == false)
        #expect(vm.canApplyToHost == true)
        #expect(vm.applyButtonTitle == "Apply to be a host")
        #expect(profiles.fetchMyHostApplicationCallCount == 1)
    }

    // MARK: Error path

    @Test func loadProfileFailure_setsErrorState() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .failure(TestError.notStubbed)
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityService())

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
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityService())

        await vm.load()

        #expect(vm.isHost == true)
        #expect(vm.canApplyToHost == false)
        #expect(vm.hostApplication == nil)
        #expect(profiles.fetchMyHostApplicationCallCount == 0)   // skipped for hosts
    }

    // MARK: Application states

    @Test func pendingApplication_blocksApplying() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(Fixtures.application(status: "pending"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityService())

        await vm.load()

        #expect(vm.hasPendingApplication == true)
        #expect(vm.canApplyToHost == false)
    }

    @Test func rejectedApplication_offersReapply() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        profiles.hostApplicationResult = .success(Fixtures.application(status: "rejected"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityService())

        await vm.load()

        #expect(vm.canApplyToHost == true)
        #expect(vm.applyButtonTitle == "Re-apply to host")
    }

    // MARK: Facility management flag

    @Test func managesFacility_trueWhenManagingOne() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        let facilities = MockFacilityService()
        facilities.managedResult = .success([Fixtures.facility()])
        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)

        await vm.load()

        #expect(vm.managesFacility == true)
        #expect(facilities.fetchManagedCallCount == 1)
    }

    // MARK: Secondary-read resilience (edge)

    @Test func facilityFetchFailure_doesNotFailScreen() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(isHost: false))
        let facilities = MockFacilityService()
        facilities.managedResult = .failure(TestError.notStubbed)   // secondary read throws
        let vm = ProfileViewModel(profileService: profiles, facilityService: facilities)

        await vm.load()

        #expect(vm.state == .loaded)          // primary profile still loaded
        #expect(vm.managesFacility == false)  // degrades gracefully
    }

    // MARK: Post-edit update (no reload / no extra fetch)

    @Test func profileWasUpdated_reflectsWithoutRefetch() async {
        let profiles = MockProfileService()
        profiles.myProfileResult = .success(Fixtures.profile(displayName: "Old"))
        let vm = ProfileViewModel(profileService: profiles, facilityService: MockFacilityService())
        await vm.load()

        let updated = Fixtures.profile(displayName: "New")
        vm.profileWasUpdated(updated)

        #expect(vm.profile?.displayName == "New")
        #expect(profiles.fetchMyProfileCallCount == 1)   // not re-fetched
    }
}
