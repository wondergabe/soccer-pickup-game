//
//  ProfileViewModel.swift
//  Game Finded
//
//  Presentation state for the Profile tab: the user's profile and their
//  host-application status. All I/O is delegated to injected service protocols so
//  the view does no networking and this type is testable against mocks.
//
//  Facility management and admin tools now live in the getkickr.com backend portal;
//  the app reads facility/slot/match data but no longer surfaces those write flows.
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
    private(set) var hostApplication: HostApplication?
    /// One-off error surfaced after an action (e.g. submitting a host application).
    var actionError: String?
    /// Facilities the signed-in user manages, read best-effort from the shared
    /// backend. Non-empty means we surface the read-only Facility dashboard entry.
    private(set) var managedFacilities: [Facility] = []

    private let profileService: ProfileServicing
    private let facilityService: FacilityAdminServicing

    init(
        profileService: ProfileServicing = ProfileService(),
        facilityService: FacilityAdminServicing = FacilityAdminService()
    ) {
        self.profileService = profileService
        self.facilityService = facilityService
    }

    // MARK: - Derived state

    var isHost: Bool { profile?.isHost == true }
    /// Whether to show the Facility section (the user manages ≥ 1 facility).
    var managesFacilities: Bool { !managedFacilities.isEmpty }
    /// Row title for the Facility entry: names the venue when there's just one,
    /// otherwise counts them.
    var facilityRowTitle: String {
        managedFacilities.count == 1
            ? (managedFacilities.first?.name ?? "Facility Dashboard")
            : "Facility Dashboards (\(managedFacilities.count))"
    }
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
            hostApplication = loaded.isHost ? nil : (try? await profileService.fetchMyHostApplication())
            managedFacilities = (try? await facilityService.managedFacilities()) ?? []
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

    /// Submits a completed host-application draft. Returns `true` on success (the
    /// caller dismisses the sheet), or `false` after surfacing `actionError`. The
    /// draft is expected to already be `.isComplete`; the button gating enforces it.
    func submitHostApplication(_ draft: HostApplicationDraft) async -> Bool {
        actionError = nil
        do {
            try await profileService.applyToHost(draft)
            await reloadApplication()
            return true
        } catch {
            actionError = "Couldn't submit your application. You may already have one pending — pull to refresh and try again."
            return false
        }
    }
}
