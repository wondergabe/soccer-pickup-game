//
//  OnboardingFlowView.swift
//  Game Finded
//
//  The first-run player setup, driven by PlayerOnboardingViewModel: a premium
//  BrandLockup welcome (with a Sign in escape hatch for returning players), name +
//  avatar, a position chip grid, permission primers, and a confetti finish that
//  drops the player straight into the feed. There is no skill question anywhere.
//
//  Design-system + haptics bar apply throughout: an animated progress header, spring
//  step transitions, Haptics.tap() on a successful advance, and the VM's own
//  warning() when a step won't validate.
//

import SwiftUI
import PhotosUI

struct OnboardingFlowView: View {
    /// Called once the flow finishes (or the celebration completes) so the host can
    /// dismiss the cover and reveal the feed.
    var onFinished: () -> Void
    /// Called when a returning player taps "Sign in" — the host signs them out so
    /// they land back on the auth screen to log into their existing account.
    var onSignIn: () -> Void
    /// A name to seed the field with (e.g. the name Apple returned on sign-up), so a
    /// new Apple user doesn't have to retype what we already know.
    var prefilledName: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel = PlayerOnboardingViewModel()
    @State private var photoItem: PhotosPickerItem?
    @State private var showConfetti = false
    @State private var welcomeAppeared = false
    @State private var didSeedName = false

    /// The signature spring for step transitions and the progress fill.
    private let stepSpring = Motion.gentleSpring

    var body: some View {
        @Bindable var viewModel = viewModel

        ZStack {
            Brand.background.ignoresSafeArea()

            VStack(spacing: 0) {
                if showsHeader { header }

                ZStack {
                    switch viewModel.currentStep {
                    case .welcome:       welcomeStep.brandTransition(Motion.slide)
                    case .nameAvatar:    nameAvatarStep(viewModel).brandTransition(Motion.slide)
                    case .positionSkill: positionStep.brandTransition(Motion.slide)
                    case .permissions:   permissionsStep.brandTransition(Motion.slide)
                    case .done:          doneStep.brandTransition(Motion.slide)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .brandAnimation(Motion.gentleSpring, value: viewModel.currentStep)
            }

            if showConfetti {
                ConfettiView { onFinished() }
                    .ignoresSafeArea()
            }
        }
        .onChange(of: photoItem) { _, item in
            Task {
                guard let item,
                      let data = try? await item.loadTransferable(type: Data.self) else { return }
                viewModel.avatarData = data
                await viewModel.uploadAvatar()
            }
        }
        .onChange(of: viewModel.currentStep) { _, step in
            // Reaching Done is the payoff: celebration haptic + confetti, then feed.
            if step == .done {
                HapticEngine.shared.playCelebration()
                showConfetti = true
            }
        }
        .onAppear {
            // Prefill the name Apple gave us (once), unless the player already typed one.
            guard !didSeedName else { return }
            didSeedName = true
            if viewModel.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let prefilledName, !prefilledName.isEmpty {
                viewModel.displayName = prefilledName
            }
        }
    }

    // MARK: - Progress header

    /// The header (Back + animated progress) is shown for the working steps, but not
    /// for the full-bleed welcome and done moments.
    private var showsHeader: Bool {
        switch viewModel.currentStep {
        case .welcome, .done: false
        default: true
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            if viewModel.currentStep.previous != nil {
                Button {
                    Haptics.tap()
                    withAnimation(reduceMotion ? nil : stepSpring) { viewModel.back() }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)
                        .background(Brand.card, in: Circle())
                        .softCardShadow()
                }
                .accessibilityLabel("Back")
            }

            ProgressTrack(fraction: progressFraction)
                .frame(height: 6)
                .animation(stepSpring, value: progressFraction)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    /// 0 on welcome … 1 on done, so the bar fills as the player moves through.
    private var progressFraction: Double {
        let total = Double(PlayerOnboardingViewModel.Step.allCases.count - 1)
        return total > 0 ? Double(viewModel.currentStep.rawValue) / total : 0
    }

    // MARK: - Welcome

    /// A premium, ~2-second branded moment: the lockup eases in, then the CTAs.
    /// Nothing auto-navigates, so a returning player always has time to hit Sign in;
    /// tapping Get Started skips straight ahead.
    private var welcomeStep: some View {
        VStack(spacing: 28) {
            Spacer()
            BrandLockup(markSize: 76)
                .scaleEffect(welcomeAppeared ? 1 : 0.92)
                .opacity(welcomeAppeared ? 1 : 0)
            Text("Pickup soccer, sorted.\nLet's set you up.")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)
                .opacity(welcomeAppeared ? 1 : 0)
            Spacer()
            VStack(spacing: 14) {
                primaryButton(title: "Get Started", enabled: true) { advance() }
                Button {
                    Haptics.tap()
                    onSignIn()
                } label: {
                    (Text("Already have an account? ").foregroundStyle(.secondary)
                        + Text("Sign in").foregroundStyle(Brand.primary).fontWeight(.semibold))
                        .font(.subheadline)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .opacity(welcomeAppeared ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.75)) {
                welcomeAppeared = true
            }
        }
    }

    // MARK: - Name + avatar

    private func nameAvatarStep(_ viewModel: PlayerOnboardingViewModel) -> some View {
        @Bindable var viewModel = viewModel
        return stepScaffold(
            title: "Who are you?",
            subtitle: "Your name and photo help teammates recognize you on rosters.",
            primaryTitle: "Continue",
            primaryEnabled: viewModel.canAdvance,
            primaryAction: { advance() }
        ) {
            VStack(spacing: 20) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    InitialsAvatar(
                        name: viewModel.displayName.isEmpty ? "?" : viewModel.displayName,
                        imageURL: viewModel.avatarURL,
                        size: 104
                    )
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: viewModel.isUploadingAvatar ? "arrow.triangle.2.circlepath" : "camera.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                            .background(Brand.primary, in: Circle())
                            .overlay(Circle().stroke(Brand.card, lineWidth: 2))
                    }
                }
                .buttonStyle(.plain)

                TextField("Your name", text: $viewModel.displayName)
                    .textContentType(.name)
                    .font(.title3.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .softCardShadow()
            }
        }
    }

    // MARK: - Position (no skill anywhere)

    private var positionStep: some View {
        stepScaffold(
            title: "Where do you play?",
            subtitle: "Pick your spot — we'll prefill it when you join a game. You can always change it.",
            primaryTitle: "Continue",
            primaryEnabled: viewModel.canAdvance,
            primaryAction: { advance() }
        ) {
            ChoiceGrid(options: Self.positions, selection: viewModel.preferredPosition) { value in
                viewModel.preferredPosition = value
            }
            .sensoryFeedback(.selection, trigger: viewModel.preferredPosition)
        }
    }

    // MARK: - Permissions

    private var permissionsStep: some View {
        stepScaffold(
            title: "Stay in the game",
            subtitle: "Both are optional — enable what helps, skip the rest.",
            primaryTitle: viewModel.isSaving ? "Finishing…" : "Finish",
            primaryEnabled: !viewModel.isSaving,
            primaryAction: { Task { await viewModel.finish() } }
        ) {
            VStack(spacing: 14) {
                PermissionCard(
                    systemImage: "location.fill",
                    title: "Find games near you",
                    message: "So we can show games near you and sort the feed by distance.",
                    granted: viewModel.locationGranted,
                    action: { await viewModel.requestLocation() }
                )
                PermissionCard(
                    systemImage: "bell.badge.fill",
                    title: "Never miss kickoff",
                    message: "So we can remind you a couple hours before your game starts.",
                    granted: viewModel.notificationsGranted,
                    action: { await viewModel.requestNotifications() }
                )
                Text("You can change these anytime in Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    // MARK: - Done

    private var doneStep: some View {
        VStack(spacing: 22) {
            Spacer()
            BrandMark(size: 88)
                .shadow(color: Brand.primary.opacity(0.35), radius: 24, y: 12)
            VStack(spacing: 8) {
                Text("You're all set! 🎉")
                    .font(.system(size: 28, weight: .heavy)).tracking(-0.4)
                Text("Time to find your next game.")
                    .font(.title3).foregroundStyle(.secondary)
            }
            Spacer()
            primaryButton(title: "Let's Go", enabled: true) {
                Haptics.tap()
                onFinished()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Shared scaffold

    /// A working step: title/subtitle, scrollable content, and a sticky primary bar.
    @ViewBuilder
    private func stepScaffold<Content: View>(
        title: String,
        subtitle: String,
        primaryTitle: String,
        primaryEnabled: Bool,
        primaryAction: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(.system(size: 30, weight: .heavy)).tracking(-0.5)
                        Text(subtitle)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            primaryButton(title: primaryTitle, enabled: primaryEnabled, action: primaryAction)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(.bar)
        }
    }

    /// The pill CTA, glowing while it's the inviting next action.
    private func primaryButton(title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(enabled ? Brand.primary : Color(.systemFill))
                )
                .pulsingGlow(Brand.primary, active: enabled)
        }
        .buttonStyle(PressableCardStyle())
        .disabled(!enabled)
    }

    // MARK: - Navigation

    /// Advance with a confirming tap on success; the VM fires its own warning() when
    /// a step won't validate, so failure feedback isn't doubled here.
    private func advance() {
        if viewModel.canAdvance { Haptics.tap() }
        withAnimation(reduceMotion ? nil : stepSpring) { viewModel.advance() }
    }

    // MARK: - Options

    /// Positions in the roster's own vocabulary (any / goalkeeper / outfield) — no
    /// skill tiers, ever.
    private static let positions: [ChoiceOption] = [
        ChoiceOption(value: "any", label: "Anywhere"),
        ChoiceOption(value: "goalkeeper", label: "Goalkeeper"),
        ChoiceOption(value: "outfield", label: "Outfield"),
    ]
}

// MARK: - Progress track

/// A capsule track with an animated pitch-green fill.
private struct ProgressTrack: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.systemFill))
                Capsule()
                    .fill(Brand.primary)
                    .frame(width: max(6, geo.size.width * fraction))
            }
        }
    }
}

// MARK: - Choice chips

private struct ChoiceOption: Identifiable {
    let value: String
    let label: String
    var id: String { value }
}

/// A responsive grid of tappable choice chips (flows to as many columns as fit).
private struct ChoiceGrid: View {
    let options: [ChoiceOption]
    let selection: String?
    let onSelect: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(options) { option in
                Button {
                    onSelect(option.value)
                } label: {
                    ChoiceChip(label: option.label, selected: selection == option.value)
                }
                .buttonStyle(PressableCardStyle())
            }
        }
    }
}

private struct ChoiceChip: View {
    let label: String
    let selected: Bool

    var body: some View {
        Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? .white : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? Brand.primary : Brand.card)
                    .softCardShadow()
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? Brand.primary : Brand.line, lineWidth: selected ? 0 : 1)
            )
            .animation(.snappy(duration: 0.18), value: selected)
    }
}

// MARK: - Permission card

/// A friendly explainer card that primes a single permission. Turns into a confirmed
/// state once granted; a denial simply leaves the Allow button in place (skippable).
private struct PermissionCard: View {
    let systemImage: String
    let title: String
    let message: String
    let granted: Bool?
    let action: () async -> Void

    @State private var isRequesting = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Brand.primary)
                .frame(width: 44, height: 44)
                .background(Brand.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(message)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if granted == true {
                    Label("Enabled", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.primary)
                        .padding(.top, 4)
                } else {
                    Button {
                        Haptics.tap()
                        isRequesting = true
                        Task { await action(); isRequesting = false }
                    } label: {
                        Text(granted == false ? "Try again" : "Allow")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(Brand.primary)
                    .disabled(isRequesting)
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
        .animation(.snappy, value: granted)
    }
}
