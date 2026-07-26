//
//  GamePricing.swift
//  Game Finded
//
//  Launch-standard roster invariants. Retail money itself remains server-owned;
//  these values keep hosting UX aligned with the supported 7v7 / 8v8 products.
//

import Foundation

enum GameFormat: String, CaseIterable, Identifiable {
    case sevenVSeven = "7v7"
    case eightVEight = "8v8"

    var id: String { rawValue }
    var title: String { rawValue }
    var capacity: Int {
        switch self {
        case .sevenVSeven: 14
        case .eightVEight: 16
        }
    }
    var minimumAttendance: Int {
        switch self {
        case .sevenVSeven: 12
        case .eightVEight: 14
        }
    }
    var complimentarySpots: Int { 1 }
    var minimumPaidPlayers: Int { minimumAttendance - complimentarySpots }

    init?(playerCap: Int) {
        switch playerCap {
        case 14: self = .sevenVSeven
        case 16: self = .eightVEight
        default: return nil
        }
    }
}
