//
//  AppLegal.swift
//  Game Finded
//
//  The one place the company behind the app is spelled out. "kickr" is the brand
//  players see; **kickr LLC** is the Colorado company that operates it — the name
//  that has to appear in agreements, the copyright notice, and anywhere else a
//  real legal party is being named. Everything here is pure except the bundle
//  lookups, which are split off behind explicit parameters so they unit-test.
//

import Foundation

enum AppLegal {

    // MARK: - Rollout control

    enum LegalLifecycleMode {
        case prelaunchSimulation
        case productionDisabled
        case production
    }

    /// Pre-launch builds exercise the complete legal UX against isolated,
    /// in-memory fixtures. This never writes approval evidence to Supabase and
    /// every document surface identifies the simulation as not counsel-approved.
    static let legalLifecycleMode: LegalLifecycleMode = .prelaunchSimulation

    static var enforcesLegalPublicationLifecycle: Bool {
        legalLifecycleMode != .productionDisabled
    }

    static var usesSimulatedCounselApproval: Bool {
        legalLifecycleMode == .prelaunchSimulation
    }

    // MARK: - Identity

    /// Consumer-facing brand. Lowercase on purpose — it's a wordmark.
    static let brandName = "kickr"

    /// Registered legal entity that operates the app.
    static let entityName = "kickr LLC"

    /// State of formation.
    static let formationState = "Colorado"

    /// Long form, used the first time the entity is named in an agreement.
    static let entityDescription = "\(entityName), a \(formationState) limited liability company"

    /// Plain-English "who runs this" line for the Profile footer.
    static let operatorLine = "\(brandName) is operated by \(entityDescription)."

    // MARK: - Copyright

    /// `© 2026 kickr LLC` — year passed in so the string is deterministic in tests.
    static func copyright(year: Int) -> String { "© \(year) \(entityName)" }

    /// Copyright notice for the current calendar year.
    static var copyrightNotice: String {
        copyright(year: Calendar.current.component(.year, from: Date()))
    }

    // MARK: - Version

    /// `v1.0 (2)`, or `v1.0` when there's no build number to show.
    static func versionLine(shortVersion: String?, build: String?) -> String? {
        guard let shortVersion, !shortVersion.isEmpty else { return nil }
        guard let build, !build.isEmpty else { return "v\(shortVersion)" }
        return "v\(shortVersion) (\(build))"
    }

    /// Version line for the running app, read from the main bundle.
    static var versionLine: String? {
        versionLine(
            shortVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        )
    }

    /// `© 2026 kickr LLC · v1.0 (2)` — the small print at the bottom of Profile.
    /// Falls back to the bare copyright notice when the bundle has no version.
    static func footerLine(copyright: String, version: String?) -> String {
        guard let version, !version.isEmpty else { return copyright }
        return "\(copyright) · \(version)"
    }

    /// Footer line for the running app.
    static var footerLine: String {
        footerLine(copyright: copyrightNotice, version: versionLine)
    }
}
