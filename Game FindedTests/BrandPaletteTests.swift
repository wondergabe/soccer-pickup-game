//
//  BrandPaletteTests.swift
//  Game FindedTests
//
//  Verifies the design tokens stay pinned to the kickr brand guide (§05 Color):
//  the `Color(hex:)` parser and every palette value that's defined from a hex
//  literal. Guards against silent drift if someone tweaks a token.
//

import Testing
import SwiftUI
@testable import Game_Finded

struct BrandPaletteTests {

    /// Resolves a SwiftUI `Color` to rounded 0–255 sRGB components.
    private func rgb(_ color: Color) -> (r: Int, g: Int, b: Int) {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// Component-wise equality with ±1 tolerance to absorb color-space rounding.
    private func matches(_ color: Color, _ expected: (Int, Int, Int)) -> Bool {
        let c = rgb(color)
        return abs(c.r - expected.0) <= 1 && abs(c.g - expected.1) <= 1 && abs(c.b - expected.2) <= 1
    }

    // MARK: - Hex parser

    @Test func hexInit_parsesSixDigitValue() {
        #expect(matches(Color(hex: "#1CA861"), (28, 168, 97)))
    }

    @Test func hexInit_toleratesMissingHash() {
        #expect(matches(Color(hex: "1CA861"), (28, 168, 97)))
    }

    // MARK: - Palette pinned to the guide

    @Test func greens_matchBrandGuide() {
        #expect(matches(Brand.primaryDeep, (23, 138, 80)))   // Deep Green  #178A50
        #expect(matches(Brand.greenLite, (34, 192, 110)))    // Icon light  #22C06E
        #expect(matches(Brand.teal, (14, 158, 134)))         // Icon dark   #0E9E86
    }

    @Test func neutrals_matchBrandGuide() {
        #expect(matches(Brand.ink, (11, 11, 12)))            // Ink         #0B0B0C
        #expect(matches(Brand.secondary, (138, 138, 142)))   // Secondary   #8A8A8E
        #expect(matches(Brand.ground, (242, 242, 247)))      // Ground      #F2F2F7
        #expect(matches(Brand.background, (245, 240, 227)))  // Beige page bg #F5F0E3
        #expect(matches(Brand.line, (230, 230, 235)))        // Line        #E6E6EB
    }

    @Test func functional_matchBrandGuide() {
        #expect(matches(Brand.assists, (46, 125, 246)))      // Assists     #2E7DF6
        #expect(matches(Brand.games, (255, 122, 61)))        // Games       #FF7A3D
        #expect(matches(Brand.warning, (255, 149, 0)))       // Warning     #FF9500
        #expect(matches(Brand.destructive, (255, 59, 48)))   // Destructive #FF3B30
        #expect(matches(Brand.deadInventory, (232, 161, 58))) // Dead amber #E8A13A
    }
}
