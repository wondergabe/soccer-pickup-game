//
//  MapStack.swift
//  Game Finded
//
//  Pure, view-agnostic helper for the Nearby map. When several games sit at
//  effectively one venue (identical facility coordinates — e.g. a 6pm and an 8pm
//  game at the same field), zoom-to-fit can't pull the pins apart because they
//  share a point. This decides that case so the map can offer a pick-a-time list
//  instead of a useless zoom. Side-effect-free and unit-tested.
//

import CoreLocation

enum MapStack {
    /// Max spread (in degrees, latitude and longitude) for a group of games to count
    /// as one location. ~0.0007° ≈ 75m — looser than GPS/coordinate rounding noise,
    /// far tighter than the gap between two genuinely distinct facilities.
    static let sameLocationThreshold: CLLocationDegrees = 0.0007

    /// True when every coordinate falls inside a `threshold`-sized box — i.e. the
    /// games share a venue and can't be separated by zooming. Always false for a
    /// single game (nothing to disambiguate).
    static func isSingleLocation(_ coordinates: [CLLocationCoordinate2D],
                                 threshold: CLLocationDegrees = sameLocationThreshold) -> Bool {
        guard coordinates.count > 1 else { return false }
        let lats = coordinates.map(\.latitude)
        let lons = coordinates.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return false }
        return (maxLat - minLat) <= threshold && (maxLon - minLon) <= threshold
    }
}
