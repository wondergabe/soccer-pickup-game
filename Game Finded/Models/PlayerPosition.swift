//
//  PlayerPosition.swift
//  Game Finded
//
//  The single position vocabulary used by profiles, signup, rosters, and ranking.
//  Decoding normalizes legacy database values while encoding writes canonical codes.
//

import Foundation

enum PlayerPosition: String, CaseIterable, Identifiable, Hashable {
    case any
    case striker = "st"
    case midfield = "cm"
    case defense = "cb"
    case goalkeeper = "gk"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .any: "Any"
        case .striker: "ST"
        case .midfield: "CM"
        case .defense: "CB"
        case .goalkeeper: "GK"
        }
    }

    var title: String {
        switch self {
        case .any: "Any"
        case .striker: "Striker"
        case .midfield: "Midfield"
        case .defense: "Defense"
        case .goalkeeper: "Goalkeeper"
        }
    }

    var selectionLabel: String {
        self == .any ? title : "\(shortLabel) — \(title)"
    }

    nonisolated init(normalizing value: String?) {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "st", "striker", "forward", "fw":
            self = .striker
        case "cm", "midfield", "midfielder", "mf":
            self = .midfield
        case "cb", "defense", "defence", "defender", "df":
            self = .defense
        case "gk", "goalkeeper", "goalie", "keeper":
            self = .goalkeeper
        default:
            self = .any
        }
    }
}

extension PlayerPosition: Codable {
    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(normalizing: try container.decode(String.self))
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
