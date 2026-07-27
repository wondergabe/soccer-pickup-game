//
//  PlayerOnboardingViewModelTests.swift
//  Game FindedTests
//
//  Step gating for the first-run player setup, the skippable-permissions path, and
//  finish() persisting profile + prefs + the onboarding flag — all against mocks.
//

import Testing
import Foundation
import CoreLocation
@testable import Game_Finded

@MainActor
struct PlayerOnboardingViewModelTests {

    // MARK: - Step gating

    @Test func welcome_advancesFreely() {
        let vm = makeVM()
        #expect(vm.currentStep == .welcome)
        #expect(vm.canAdvance == true)

        vm.advance()
        #expect(vm.currentStep == .nameAvatar)
    }

    @Test func nameAvatar_blocksUntilNameEntered() {
        let vm = makeVM()
        vm.advance()                       // → nameAvatar

        #expect(vm.canAdvance == false)
        vm.advance()
        #expect(vm.currentStep == .nameAvatar)         // stayed put
        #expect(vm.errorMessage == "Enter your name.")

        vm.displayName = "Gabe"
        #expect(vm.canAdvance == true)
        vm.advance()
        #expect(vm.currentStep == .positionSkill)
        #expect(vm.errorMessage == nil)
    }

    @Test func positionSkill_blocksUntilPositionChosen() {
        let vm = makeVM()
        vm.displayName = "Gabe"
        vm.advance(); vm.advance()          // welcome → nameAvatar → positionSkill
        #expect(vm.currentStep == .positionSkill)

        #expect(vm.canAdvance == false)
        vm.advance()
        #expect(vm.currentStep == .positionSkill)
        #expect(vm.errorMessage == "Pick your preferred position.")

        vm.preferredPosition = .goalkeeper
        #expect(vm.canAdvance == true)
        vm.advance()
        #expect(vm.currentStep == .permissions)
    }

    @Test func permissions_areSkippable_advanceWithoutAsking() {
        let vm = makeVM()
        navigateToPermissions(vm)

        // Never called requestLocation / requestNotifications — still advances.
        #expect(vm.canAdvance == true)
        #expect(vm.locationGranted == nil)
        #expect(vm.notificationsGranted == nil)
        vm.advance()
        #expect(vm.currentStep == .done)
    }

    @Test func back_returnsToPreviousStepAndClearsError() {
        let vm = makeVM()
        vm.advance()                        // → nameAvatar
        vm.advance()                        // blocked, sets error
        #expect(vm.errorMessage != nil)

        vm.back()                           // → welcome
        #expect(vm.currentStep == .welcome)
        #expect(vm.errorMessage == nil)
    }

    // MARK: - Permission intents (prime)

    @Test func requestLocation_recordsGrantOutcome() async {
        let granted = makeVM(location: MockLocationService(coordinate: CLLocationCoordinate2D(latitude: 39.7, longitude: -104.9)))
        await granted.requestLocation()
        #expect(granted.locationGranted == true)

        let denied = makeVM(location: MockLocationService(coordinate: nil))
        await denied.requestLocation()
        #expect(denied.locationGranted == false)
    }

    @Test func requestNotifications_recordsGrantOutcome() async {
        let notifications = MockNotificationService()
        let vm = makeVM(notifications: notifications)
        await vm.requestNotifications()
        #expect(vm.notificationsGranted == true)   // mock authorizes
    }

    // MARK: - Finish

    @Test func skipPermissionsPath_finishCompletesAndRecordsAllCalls() async {
        let profiles = MockProfileService()
        let vm = makeVM(profiles: profiles)

        // Walk the flow with valid data, skipping the permission prompts entirely.
        vm.displayName = "  Gabe  "                 // trimmed on save
        vm.advance()                                // welcome → nameAvatar
        vm.advance()                                // nameAvatar → positionSkill
        vm.preferredPosition = .midfield
        vm.advance()                                // positionSkill → permissions
        #expect(vm.currentStep == .permissions)

        vm.prefs = Fixtures.playerPrefs(defaultPosition: nil)   // days/times from the UI
        await vm.finish()

        #expect(vm.didComplete == true)
        #expect(vm.currentStep == .done)
        #expect(vm.errorMessage == nil)

        // Profile saved with trimmed name + chosen position.
        #expect(profiles.updatedProfiles.count == 1)
        #expect(profiles.updatedProfiles.first?.displayName == "Gabe")
        #expect(profiles.updatedProfiles.first?.preferredPosition == "cm")

        // Prefs saved, with the position carried into the default.
        #expect(profiles.updatedPrefs.count == 1)
        #expect(profiles.updatedPrefs.first?.defaultPosition == .midfield)
        #expect(profiles.updatedPrefs.first?.preferredDays == [1, 3, 5])

        // Onboarding flag flipped exactly once.
        #expect(profiles.setOnboardingCompletedCallCount == 1)
    }

    @Test func finishCompletesEvenWhenWritesFail() async {
        // Persistence is best-effort: a failing profile write must NOT trap the
        // player in the guide — finish still completes and dismisses.
        let profiles = MockProfileService()
        profiles.mutationError = TestError.notStubbed
        let vm = makeVM(profiles: profiles)
        vm.displayName = "Gabe"
        vm.preferredPosition = .midfield

        await vm.finish()

        #expect(vm.didComplete == true)
        #expect(vm.currentStep == .done)
        #expect(vm.errorMessage == nil)
    }

    @Test func finish_blocksWhenContentInvalid() async {
        let profiles = MockProfileService()
        let vm = makeVM(profiles: profiles)
        // No name, no position.

        await vm.finish()

        #expect(vm.didComplete == false)
        #expect(vm.errorMessage == "Enter your name.")
        #expect(profiles.updatedProfiles.isEmpty)
        #expect(profiles.updatedPrefs.isEmpty)
        #expect(profiles.setOnboardingCompletedCallCount == 0)
    }

    // MARK: - Helpers

    // Mocks are @MainActor, so build them in this isolated body (default-argument
    // expressions are nonisolated and can't construct them).
    private func makeVM(
        profiles: MockProfileService? = nil,
        location: MockLocationService? = nil,
        notifications: MockNotificationService? = nil
    ) -> PlayerOnboardingViewModel {
        PlayerOnboardingViewModel(
            profileService: profiles ?? MockProfileService(),
            location: location ?? MockLocationService(),
            notifications: notifications ?? MockNotificationService()
        )
    }

    /// Advances with valid data from welcome to the permissions step.
    private func navigateToPermissions(_ vm: PlayerOnboardingViewModel) {
        vm.displayName = "Gabe"
        vm.preferredPosition = .midfield
        vm.advance()   // welcome → nameAvatar
        vm.advance()   // nameAvatar → positionSkill
        vm.advance()   // positionSkill → permissions
    }
}
