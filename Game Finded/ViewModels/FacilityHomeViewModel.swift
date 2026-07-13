//
//  FacilityHomeViewModel.swift
//  Game Finded
//
//  Lists the facilities the signed-in user manages.
//

import Foundation
import Observation

@MainActor
@Observable
final class FacilityHomeViewModel {
    enum LoadState: Equatable { case loading, loaded, error(String) }

    private(set) var state: LoadState = .loading
    private(set) var facilities: [Facility] = []

    private let service: FacilityServicing

    init(service: FacilityServicing = FacilityService()) {
        self.service = service
    }

    func load() async {
        state = .loading
        do {
            facilities = try await service.fetchManagedFacilities()
            state = .loaded
        } catch {
            state = .error("Couldn't load your facilities.")
        }
    }
}
