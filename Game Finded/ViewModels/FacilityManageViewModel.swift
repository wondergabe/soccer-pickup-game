//
//  FacilityManageViewModel.swift
//  Game Finded
//
//  Drives one facility's management screen: its fields, published-slot count,
//  adding a field, and generating slots from availability rules.
//

import Foundation
import Observation

@MainActor
@Observable
final class FacilityManageViewModel {
    enum LoadState: Equatable { case loading, loaded, error(String) }

    let facility: Facility

    private(set) var state: LoadState = .loading
    private(set) var fields: [Field] = []
    private(set) var upcomingSlotCount = 0
    var actionError: String?
    var statusNote: String?

    private let service: FacilityServicing

    init(facility: Facility, service: FacilityServicing = FacilityService()) {
        self.facility = facility
        self.service = service
    }

    func load() async {
        state = .loading
        do {
            fields = try await service.fetchFields(facilityId: facility.id)
            upcomingSlotCount = ((try? await service.fetchUpcomingSlots(facilityId: facility.id)) ?? []).count
            state = .loaded
        } catch {
            state = .error("Couldn't load this facility.")
        }
    }

    func addField(name: String, size: String, surface: String?, price: Double) async {
        do {
            try await service.createField(facilityId: facility.id, name: name, size: size, surface: surface, defaultPrice: price)
            Haptics.success()
            await load()
        } catch {
            actionError = "Couldn't add the field. Please try again."
        }
    }

    func generateSlots() async {
        do {
            let created = try await service.generateSlots(daysAhead: 14)
            statusNote = "Generated \(created) new slot\(created == 1 ? "" : "s")."
            Haptics.success()
            await load()
        } catch {
            actionError = "Couldn't generate slots. Please try again."
        }
    }
}
