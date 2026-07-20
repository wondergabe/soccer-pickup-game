//
//  DeepLink.swift
//  Game Finded
//
//  Pure URL → route parsing for both link forms, kept in one place so the app,
//  the notification router, and the share sheet all agree:
//    • Universal Link (primary): https://getkickr.com/match/{uuid}
//    • Custom-scheme fallback:    kickr://match/{uuid}
//  View-agnostic and side-effect-free, so it's unit-tested in isolation.
//

import Foundation

enum DeepLink: Equatable {
    case match(UUID)

    static let webHost = "getkickr.com"
    static let customScheme = "kickr"

    /// Parses a supported link into a route, or nil for anything else (wrong host,
    /// wrong scheme, unknown path, malformed id).
    static func parse(_ url: URL) -> DeepLink? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else { return nil }

        // Path segments with empties dropped (handles leading/trailing slashes).
        var segments = components.path.split(separator: "/").map(String.init)

        switch scheme {
        case "https", "http":
            guard let host = components.host?.lowercased(),
                  host == webHost || host == "www.\(webHost)" else { return nil }
        case customScheme:
            // kickr://match/{id} parses as host="match", path="/{id}", so fold the
            // host back in as the first path segment.
            if let host = components.host, !host.isEmpty {
                segments.insert(host, at: 0)
            }
        default:
            return nil
        }

        guard segments.count == 2,
              segments[0].lowercased() == "match",
              let id = UUID(uuidString: segments[1]) else { return nil }
        return .match(id)
    }

    /// The canonical shareable Universal Link for a match.
    static func webURL(matchId: UUID) -> URL {
        // Force-unwrap is safe: the components are always valid.
        URLComponents(string: "https://\(webHost)/match/\(matchId.uuidString)")!.url!
    }
}
