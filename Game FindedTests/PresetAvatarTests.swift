//
//  PresetAvatarTests.swift
//  Game FindedTests
//
//  Unit tests for the curated avatar catalog. The slug set is a published contract:
//  the `profiles.avatar_preset` CHECK constraint and the kickr-web renderer both key
//  off these exact strings, so the catalog is pinned here — changing it requires a
//  visible test diff, the same way LegalDocumentTests pins the open decisions.
//

import Testing
import Foundation
@testable import Game_Finded

struct PresetAvatarTests {

    // MARK: - The published contract

    /// The exact slugs shipped to the database constraint and the web app.
    private let contract: Set<String> = [
        "ball", "boot", "gloves", "bottle", "cone",
        "corner-flag", "pitch", "jersey", "stopwatch", "armband"
    ]

    @Test func catalogMatchesThePublishedSlugContract() {
        #expect(Set(PresetAvatar.all.map(\.slug)) == contract)
    }

    @Test func catalogOffersTenChoices() {
        #expect(PresetAvatar.all.count == 10)
    }

    // MARK: - Invariants that keep the grid legible

    @Test func slugsAreUnique() {
        #expect(Set(PresetAvatar.all.map(\.slug)).count == PresetAvatar.all.count)
    }

    /// At 28pt on a roster the emblem is a silhouette and colour is what tells two
    /// players apart, so a duplicate tint would collapse two avatars into one.
    @Test func tintsAreUnique() {
        #expect(Set(PresetAvatar.all.map(\.hex)).count == PresetAvatar.all.count)
    }

    @Test func everyAvatarHasALabel() {
        #expect(PresetAvatar.all.allSatisfy { !$0.label.isEmpty })
    }

    /// The DB constraint's domain is lowercase kebab-case; anything else would be
    /// accepted by the client and then rejected on write.
    @Test func slugsAreLowercaseKebabCase() {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz-")
        #expect(PresetAvatar.all.allSatisfy {
            CharacterSet(charactersIn: $0.slug).isSubset(of: allowed)
        })
    }

    @Test func tintsAreSixDigitHex() {
        #expect(PresetAvatar.all.allSatisfy {
            $0.hex.count == 7 && $0.hex.hasPrefix("#")
        })
    }

    // MARK: - Asset naming

    @Test func assetNameIsDerivedFromSlug() {
        let ball = PresetAvatar.resolve("ball")
        #expect(ball?.assetName == "avatar-ball")
    }

    @Test func hyphenatedSlugKeepsItsHyphenInTheAssetName() {
        #expect(PresetAvatar.resolve("corner-flag")?.assetName == "avatar-corner-flag")
    }

    // MARK: - Resolution

    @Test func resolveReturnsTheMatchingAvatar() {
        #expect(PresetAvatar.resolve("gloves")?.slug == "gloves")
    }

    @Test func resolveReturnsNilForAnUnknownSlug() {
        #expect(PresetAvatar.resolve("skull") == nil)
    }

    @Test func resolveReturnsNilWhenNoPresetIsSet() {
        #expect(PresetAvatar.resolve(nil) == nil)
    }

    /// A legacy uploaded avatar leaves `avatar_url` populated and `avatar_preset`
    /// empty. An empty string must not resolve, so those profiles fall through to
    /// the legacy image rather than rendering a wrong emblem.
    @Test func resolveReturnsNilForAnEmptySlug() {
        #expect(PresetAvatar.resolve("") == nil)
    }

    @Test func resolveIsIdentityOverTheWholeCatalog() {
        for avatar in PresetAvatar.all {
            #expect(PresetAvatar.resolve(avatar.slug) == avatar)
        }
    }
}
