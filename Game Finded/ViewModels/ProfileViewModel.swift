//
//  ProfileViewModel.swift
//  Game Finded
//
//  Presentation state for the Profile tab: the user's profile, whether they
//  manage a facility, and their host-application status. All I/O is delegated to
//  injected service protocols so the view does no networking and this type is
//  testable against mocks.
//

import Foundation
import Observation

@MainActor
@Observable
final class ProfileViewModel {

    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var state: LoadState = .loading
    private(set) var profile: Profile?
    private(set) var managesFacility = false
    private(set) var hostApplication: HostApplication?

    private let profileService: ProfileServicing
    private let facilityService: FacilityServicing

    init(profileService: ProfileServicing = ProfileService(),
         facilityService: FacilityServicing = FacilityService()) {
        self.profileService = profileService
        self.facilityService = facilityService
    }

    // MARK: - Derived state

    var isHost: Bool { profile?.isHost == true }
    var isAdmin: Bool { profile?.isAdmin == true }
    var hasPendingApplication: Bool { hostApplication?.status == "pending" }
    /// A non-host with no pending application may apply (or re-apply if rejected).
    var canApplyToHost: Bool { profile != nil && !isHost && !hasPendingApplication }
    var applyButtonTitle: String {
        hostApplication?.status == "rejected" ? "Re-apply to host" : "Apply to be a host"
    }
    var preferredPositionLabel: String? {
        switch profile?.preferredPosition {
        case "st": "Striker"
        case "cm": "Midfielder"
        case "cb": "Defender"
        case "gk": "Goalkeeper"
        default: nil
        }
    }

    // MARK: - Loading

    func load() async {
        state = .loading
        do {
            let loaded = try await profileService.fetchMyProfile()
            profile = loaded
            // Secondary reads are best-effort — they must not fail the whole screen.
            managesFacility = !(((try? await facilityService.fetchManagedFacilities()) ?? []).isEmpty)
            hostApplication = loaded.isHost ? nil : (try? await profileService.fetchMyHostApplication())
            state = .loaded
        } catch {
            state = .error("Couldn't load your profile. Pull to try again.")
        }
    }

    /// Called after the edit sheet saves, to reflect changes without a full reload.
    func profileWasUpdated(_ updated: Profile) {
        profile = updated
    }

    /// Called after a host application is submitted.
    func reloadApplication() async {
        hostApplication = try? await profileService.fetchMyHostApplication()
    }
}
