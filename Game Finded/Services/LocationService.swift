//
//  LocationService.swift
//  Game Finded
//
//  One-shot "where am I" lookup for near-me discovery. Wraps CLLocationManager
//  behind a protocol. Requires an Info key (NSLocationWhenInUseUsageDescription);
//  like CalendarService/HealthManager we guard its absence and every denial/failure
//  so a misconfigured build (or a user who says no) degrades to nil, never a crash.
//

import Foundation
import CoreLocation

protocol LocationProviding {
    /// Requests when-in-use authorization if needed and returns a single fix.
    /// Returns nil when location isn't configured, permission is denied/restricted,
    /// or the fix fails — the feed still works without it.
    func requestCurrentLocation() async -> CLLocationCoordinate2D?
}

struct LocationService: LocationProviding {
    func requestCurrentLocation() async -> CLLocationCoordinate2D? {
        // CoreLocation hard-crashes if the usage description is missing; bail gracefully.
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else {
            return nil
        }
        return await OneShotLocationFetcher().coordinate()
    }
}

/// Bridges CLLocationManager's delegate callbacks into a single async result.
/// Lives only for the duration of one lookup (retained by the async frame).
@MainActor
private final class OneShotLocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var didFinish = false

    func coordinate() async -> CLLocationCoordinate2D? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.delegate = self
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
            case .notDetermined:
                manager.requestWhenInUseAuthorization()   // resolves via didChangeAuthorization
            default:
                finish(nil)                                // denied / restricted
            }
        }
    }

    private func finish(_ coordinate: CLLocationCoordinate2D?) {
        guard !didFinish else { return }
        didFinish = true
        continuation?.resume(returning: coordinate)
        continuation = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                manager.requestLocation()
            case .notDetermined:
                break                                       // still waiting on the prompt
            default:
                finish(nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            finish(locations.first?.coordinate)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            finish(nil)
        }
    }
}
