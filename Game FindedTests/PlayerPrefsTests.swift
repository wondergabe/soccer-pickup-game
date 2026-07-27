//
//  PlayerPrefsTests.swift
//  Game FindedTests
//
//  Decode tests for PlayerPrefs (the profiles.prefs jsonb) and the two new Profile
//  fields (prefs + onboarding_completed). The tolerant decode must survive a fully
//  populated object, a partial one, an empty `{}`, and a row that omits the column
//  entirely (a pre-migration profile). Inline JSON mirrors the PostgREST shapes.
//

import Testing
import Foundation
@testable import Game_Finded

struct PlayerPrefsTests {

    private let decoder = JSONDecoder()

    // MARK: - PlayerPrefs standalone

    @Test func prefs_decodesFullyPopulated() throws {
        let json = """
        {
            "preferred_days": [1, 3, 5],
            "preferred_times_of_day": ["morning", "evening"],
            "default_position": "gk",
            "default_note": "Might be 5 min late"
        }
        """
        let prefs = try decoder.decode(PlayerPrefs.self, from: Data(json.utf8))
        #expect(prefs.preferredDays == [1, 3, 5])
        #expect(prefs.preferredTimesOfDay == ["morning", "evening"])
        #expect(prefs.defaultPosition == .goalkeeper)
        #expect(prefs.defaultNote == "Might be 5 min late")
    }

    @Test func prefs_decodesEmptyObjectToEmpties() throws {
        // A brand-new profile's prefs default to an empty jsonb `{}`.
        let prefs = try decoder.decode(PlayerPrefs.self, from: Data("{}".utf8))
        #expect(prefs.preferredDays.isEmpty)
        #expect(prefs.preferredTimesOfDay.isEmpty)
        #expect(prefs.defaultPosition == nil)
        #expect(prefs.defaultNote == nil)
    }

    @Test func prefs_toleratesMissingKeys() throws {
        // Only one key present — the rest fall back to their empty defaults.
        let json = """
        { "preferred_days": [6] }
        """
        let prefs = try decoder.decode(PlayerPrefs.self, from: Data(json.utf8))
        #expect(prefs.preferredDays == [6])
        #expect(prefs.preferredTimesOfDay.isEmpty)
        #expect(prefs.defaultPosition == nil)
        #expect(prefs.defaultNote == nil)
    }

    @Test func prefs_roundTripsThroughEncode() throws {
        let original = Fixtures.playerPrefs()
        let data = try JSONEncoder().encode(original)
        let restored = try decoder.decode(PlayerPrefs.self, from: data)
        #expect(restored == original)
    }

    // MARK: - Profile integration

    @Test func profile_decodesPrefsAndOnboarding() throws {
        let json = """
        {
            "id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F70",
            "display_name": "Gabe",
            "is_host": false,
            "host_rating": null,
            "host_rating_count": 0,
            "onboarding_completed": true,
            "prefs": {
                "preferred_days": [2, 4],
                "preferred_times_of_day": ["afternoon"],
                "default_position": "cm",
                "default_note": null
            }
        }
        """
        let profile = try decoder.decode(Profile.self, from: Data(json.utf8))
        #expect(profile.onboardingCompleted == true)
        #expect(profile.prefs?.preferredDays == [2, 4])
        #expect(profile.prefs?.preferredTimesOfDay == ["afternoon"])
        #expect(profile.prefs?.defaultPosition == .midfield)
        #expect(profile.prefs?.defaultNote == nil)
    }

    @Test func profile_decodesEmptyPrefsObject() throws {
        // prefs present but empty — decodes to a non-nil PlayerPrefs of empties.
        let json = """
        {
            "id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F71",
            "display_name": "Gabe",
            "is_host": false,
            "host_rating": null,
            "host_rating_count": 0,
            "onboarding_completed": false,
            "prefs": {}
        }
        """
        let profile = try decoder.decode(Profile.self, from: Data(json.utf8))
        #expect(profile.onboardingCompleted == false)
        #expect(profile.prefs != nil)
        #expect(profile.prefs?.preferredDays.isEmpty == true)
    }

    @Test func profile_toleratesMissingPrefsAndOnboarding() throws {
        // A pre-migration row that has neither column still decodes (both nil).
        let json = """
        {
            "id": "0BE0B8C1-6C2E-4E7F-9C1A-1C2B3D4E5F72",
            "display_name": "Gabe",
            "is_host": false,
            "host_rating": null,
            "host_rating_count": 0
        }
        """
        let profile = try decoder.decode(Profile.self, from: Data(json.utf8))
        #expect(profile.onboardingCompleted == nil)
        #expect(profile.prefs == nil)
    }
}
