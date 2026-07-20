//
//  PlayerOnboardingViewModel.swift
//  Game Finded
//
//  Drives the first-run player setup flow: welcome → name/avatar → position/skill →
//  permissions → done. Holds the editable profile fields + saved preferences, gates
//  step advancement with per-step validation, primes (never forces) location/notif
//  permissions, and on finish persists the profile, prefs, and onboarding flag.
//

import Foundation
import Observation

@MainActor
@Observable
final class PlayerOnboardingViewModel {

    /// The setup steps, in order. Raw values give free next/previous navigation.
    enum Step: Int, CaseIterable {
        case welcome, nameAvatar, positionSkill, permissions, done

        var next: Step? { Step(rawValue: rawValue + 1) }
        var previous: Step? { Step(rawValue: rawValue - 1) }
    }

    private(set) var currentStep: Step = .welcome

    // MARK: - Editable fields (views bind into these)

    var displayName: String = ""
    /// JPEG data for a picked avatar; uploaded via the existing ProfileService path.
    var avatarData: Data?
    var preferredPosition: String?     // "st" | "cm" | "cb" | "gk"
    var skillLevel: String?            // collected on positionSkill; UI state
    /// Saved matchmaking preferences (preferred days/times + default note). The
    /// default position is synced from `preferredPosition` on finish.
    var prefs: PlayerPrefs = PlayerPrefs()

    // MARK: - Derived / status

    /// The uploaded avatar URL once the picked image has been sent, if any.
    private(set) var avatarURL: String?
    private(set) var isUploadingAvatar = false
    private(set) var isSaving = false
    /// Set once finish() persists everything, so the caller can dismiss the flow.
    private(set) var didComplete = false

    /// Permission outcomes: nil = not yet asked or skipped; both are optional so the
    /// UI can prime without ever blocking on them.
    private(set) var locationGranted: Bool?
    private(set) var notificationsGranted: Bool?

    /// User-facing message: a step validation error or an action failure.
    var errorMessage: String?

    private let profileService: ProfileServicing
    private let location: LocationProviding
    private let notifications: NotificationScheduling

    init(
        profileService: ProfileServicing = ProfileService(),
        location: LocationProviding = LocationService(),
        notifications: NotificationScheduling = NotificationService()
    ) {
        self.profileService = profileService
        self.location = location
        self.notifications = notifications
    }

    // MARK: - Step navigation

    /// Whether the current step passes validation (drives the Next button).
    var canAdvance: Bool { validationError(for: currentStep) == nil }

    /// The user-facing reason the given step can't advance yet, or nil if valid.
    func validationError(for step: Step) -> String? {
        switch step {
        case .welcome:
            return nil

        case .nameAvatar:
            // Only the name is required; the avatar is optional.
            if displayName.trimmed.isEmpty { return "Enter your name." }
            return nil

        case .positionSkill:
            if (preferredPosition ?? "").trimmed.isEmpty { return "Pick your preferred position." }
            return nil

        case .permissions:
            // Prime, never force — both permissions are skippable.
            return nil

        case .done:
            return nil
        }
    }

    /// Move to the next step if the current one validates; otherwise surface why.
    func advance() {
        if let message = validationError(for: currentStep) {
            errorMessage = message
            Haptics.warning()
            return
        }
        errorMessage = nil
        if let next = currentStep.next { currentStep = next }
    }

    func back() {
        errorMessage = nil
        if let previous = currentStep.previous { currentStep = previous }
    }

    // MARK: - Name / avatar

    /// Uploads a picked avatar through the existing ProfileService path and stores
    /// the returned URL. Best-effort: a failure surfaces a gentle message but never
    /// blocks the flow (the photo can be added later from the profile screen).
    func uploadAvatar() async {
        guard let data = avatarData else { return }
        isUploadingAvatar = true
        defer { isUploadingAvatar = false }
        do {
            avatarURL = try await profileService.uploadAvatar(data)
            Haptics.success()
        } catch is CancellationError {
            // Benign — the flow was torn down mid-request.
        } catch {
            Haptics.warning()
            errorMessage = "Couldn't upload your photo. You can add it later."
        }
    }

    // MARK: - Permissions (prime, never force)

    /// Primes when-in-use location and records whether a fix came back. Skippable.
    func requestLocation() async {
        let coordinate = await location.requestCurrentLocation()
        locationGranted = (coordinate != nil)
    }

    /// Primes notification authorization and records the outcome. Skippable.
    func requestNotifications() async {
        notificationsGranted = await notifications.requestAuthorization()
    }

    // MARK: - Finish

    /// Persists the profile (name + position), the saved prefs, and flips the
    /// onboarding flag. Uploads a still-pending avatar first (best-effort).
    func finish() async {
        if let message = contentValidationError() {
            errorMessage = message
            Haptics.warning()
            return
        }
        isSaving = true
        defer { isSaving = false }

        // Send a picked-but-not-yet-uploaded avatar before saving the profile.
        if avatarData != nil, avatarURL == nil { await uploadAvatar() }

        // Persistence is BEST-EFFORT: a network/schema hiccup must never trap the
        // player in the guide. We save what we can and always complete — the profile
        // can be edited later from the Profile tab.
        try? await profileService.updateProfile(
            displayName: displayName.trimmed,
            preferredPosition: preferredPosition
        )

        // Carry the chosen position into the prefs' default so future joins prefill.
        var toSave = prefs
        toSave.defaultPosition = preferredPosition
        try? await profileService.updatePrefs(toSave)

        try? await profileService.setOnboardingCompleted()

        errorMessage = nil
        didComplete = true
        currentStep = .done
        Haptics.success()
    }

    // MARK: - Helpers

    /// First failing content step (name/position), so finish() can report a concrete
    /// reason even though it's reached from the non-gating permissions step.
    private func contentValidationError() -> String? {
        for step in [Step.nameAvatar, .positionSkill] {
            if let message = validationError(for: step) { return message }
        }
        return nil
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
