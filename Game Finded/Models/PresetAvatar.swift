//
//  PresetAvatar.swift
//  Game Finded
//
//  The curated avatar catalog players choose from instead of uploading a photo.
//  Ten emblems, one per hue — see PresetAvatarTests for the invariants.
//
//  Why presets: an uploaded avatar is user-generated content shown to strangers,
//  which obligates the app to filter, report, and block under App Store guideline
//  1.2. A fixed catalog satisfies the filtering half by construction, with nothing
//  to moderate and nothing to run. Faces come back if and when moderation does.
//
//  The slug is a published contract. `profiles.avatar_preset` CHECK-constrains the
//  same ten strings, and kickr-web resolves them against its own copy of the art,
//  so the catalog is the one place all three agree. Like MatchRanker / DeepLink this
//  is pure and side-effect-free — no SwiftUI, so the tint travels as a hex string
//  and Theme's `Color(hex:)` turns it into a colour at the view layer.
//

import Foundation

struct PresetAvatar: Identifiable, Hashable, Sendable {

    /// Stable identifier persisted in `profiles.avatar_preset`. Lowercase kebab-case.
    let slug: String
    /// Human-readable name, used as the accessibility label in the picker.
    let label: String
    /// The avatar's signature hue, `#RRGGBB`. The artwork carries its own gradient
    /// ground, so this is not what paints the circle — it tints the picker's
    /// selection ring so the chrome matches whatever the player picked.
    let hex: String

    var id: String { slug }

    /// The SVG imageset in Assets.xcassets. Vector-preserved, so the same art serves
    /// the 28pt roster stack and the 104pt onboarding hero.
    var assetName: String { "avatar-\(slug)" }

    // MARK: - Catalog

    /// The ten choices, in picker order. Hues are deliberately far apart: at 28pt in
    /// an `AvatarStack` the emblem reads as a silhouette and colour is what actually
    /// distinguishes one player from another.
    ///
    /// Every emblem is gear you'd see at a pickup game, and none of it implies skill —
    /// no trophies, no rankings — in line with the app's rule against surfacing it.
    static let all: [PresetAvatar] = [
        PresetAvatar(slug: "ball",        label: "Ball",        hex: "#128C4E"),
        PresetAvatar(slug: "boot",        label: "Boot",        hex: "#C4322A"),
        PresetAvatar(slug: "gloves",      label: "Gloves",      hex: "#2450C8"),
        PresetAvatar(slug: "bottle",      label: "Bottle",      hex: "#DB6D12"),
        PresetAvatar(slug: "cone",        label: "Cone",        hex: "#C08808"),
        PresetAvatar(slug: "corner-flag", label: "Corner Flag", hex: "#A32780"),
        PresetAvatar(slug: "pitch",       label: "Pitch",       hex: "#22503A"),
        PresetAvatar(slug: "jersey",      label: "Jersey",      hex: "#4635B8"),
        PresetAvatar(slug: "stopwatch",   label: "Stopwatch",   hex: "#06806D"),
        PresetAvatar(slug: "armband",     label: "Armband",     hex: "#74502A")
    ]

    private static let bySlug: [String: PresetAvatar] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.slug, $0) }
    )

    // MARK: - Resolution

    /// The avatar for a stored slug, or nil when unset, empty, or unrecognised.
    ///
    /// Returning nil rather than a default matters: a profile carrying a legacy
    /// uploaded photo has no preset, and must fall through to that image instead of
    /// being handed an emblem it never chose.
    static func resolve(_ slug: String?) -> PresetAvatar? {
        guard let slug, !slug.isEmpty else { return nil }
        return bySlug[slug]
    }
}
