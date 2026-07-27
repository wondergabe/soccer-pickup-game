//
//  FacilityManagerApprovalsViewModel.swift
//  Game Finded
//
//  Owner-only facility-manager assignment workflow. Supabase remains
//  authoritative; the app holds the form and loading state only in memory.
//

import Foundation
import Observation

@MainActor
@Observable
final class FacilityManagerApprovalsViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded
        case error(String)
    }

    private(set) var facilities: [Facility]
    var email = ""
    var selectedFacilityId: UUID?
    private(set) var state: LoadState = .loading
    private(set) var assignments: [FacilityManagerAssignment] = []
    private(set) var isApproving = false
    var actionError: String?
    var successMessage: String?

    private let service: FacilityAdminServicing

    convenience init(facilities: [Facility]) {
        self.init(facilities: facilities, service: FacilityAdminService())
    }

    init(facilities: [Facility], service: FacilityAdminServicing) {
        let sortedFacilities = facilities.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        self.facilities = sortedFacilities
        self.selectedFacilityId = sortedFacilities.first?.id
        self.service = service
    }

    var canApprove: Bool {
        !isApproving && selectedFacilityId != nil && normalizedEmail != nil
    }

    func load() async {
        state = .loading
        do {
            async let facilitiesTask = service.managedFacilities()
            async let assignmentsTask = service.facilityManagerAssignments()
            let loadedFacilities = try await facilitiesTask
            assignments = try await assignmentsTask
            facilities = loadedFacilities.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            if !facilities.contains(where: { $0.id == selectedFacilityId }) {
                selectedFacilityId = facilities.first?.id
            }
            state = .loaded
        } catch {
            state = .error("Couldn’t load facility managers. Try again.")
        }
    }

    @discardableResult
    func approve() async -> Bool {
        guard let email = normalizedEmail, let facilityId = selectedFacilityId else {
            actionError = "Enter the registered account email and select a facility."
            return false
        }
        guard !isApproving else { return false }

        isApproving = true
        actionError = nil
        successMessage = nil
        defer { isApproving = false }

        do {
            try await service.approveFacilityManager(email: email, facilityId: facilityId)
            assignments = try await service.facilityManagerAssignments()
            self.email = ""
            successMessage = "Facility manager approved."
            return true
        } catch {
            actionError = Self.friendly(error)
            return false
        }
    }

    private var normalizedEmail: String? {
        let value = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard value.contains("@"), !value.hasPrefix("@"), !value.hasSuffix("@") else {
            return nil
        }
        return value
    }

    private static func friendly(_ error: Error) -> String {
        let message = error.localizedDescription.lowercased()
        if message.contains("no registered user") || message.contains("no user") {
            return "No registered Kickr account uses that email."
        }
        if message.contains("facility not found") {
            return "That facility no longer exists. Reload and try again."
        }
        if message.contains("not authorized") {
            return "Only the app owner can approve facility managers."
        }
        return "Couldn’t approve this facility manager. Nothing was changed."
    }
}
