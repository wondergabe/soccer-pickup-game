//
//  LegalConsentView.swift
//  Game Finded
//
//  The clickwrap: the checkbox a player ticks to agree to the Terms of Service
//  and Privacy Policy, and the blocking gate shown when an account was created
//  without one.
//
//  Two deliberate choices, both about whether the assent would hold up:
//
//  • A **checkbox, unticked**, not a pre-checked box and not a "by continuing you
//    agree" footer. Assent has to be an affirmative act aimed at the agreement.
//  • The document names are **links that open the documents**, and tapping them
//    doesn't tick the box. Tap targets are separated so agreeing is never
//    something you did by accident while trying to read.
//

import SwiftUI

// MARK: - Checkbox

/// "☐ I agree to the Terms of Service and Privacy Policy."
///
/// The two document names open in-app readers; the rest of the row toggles.
struct LegalConsentCheckbox: View {
    @Binding var consent: SignupConsent
    /// Shown in red when the player tried to continue without ticking.
    var showsRequirement = false

    @State private var reading: LegalDocument?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button {
                    Haptics.tap()
                    consent.agreedToTerms.toggle()
                } label: {
                    Image(systemName: consent.agreedToTerms ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(consent.agreedToTerms ? Brand.primary
                                         : (showsRequirement ? Brand.destructive : Brand.secondary))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SignupConsent.accessibilityLabel)
                .accessibilityValue(consent.agreedToTerms ? "Agreed" : "Not agreed")
                .accessibilityAddTraits(consent.agreedToTerms ? [.isSelected] : [])

                // Rendered from Markdown so the two document names are real
                // links. `environment(\.openURL)` intercepts them so they open
                // the in-app reader instead of Safari.
                LegalInlineText(SignupConsent.markdownLabel)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            }
            .sensoryFeedback(.selection, trigger: consent.agreedToTerms)

            if showsRequirement, let message = consent.validationMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Brand.destructive)
                    .transition(.opacity)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let document = LegalDocument.allCases.first(where: { $0.url == url }) else {
                return .systemAction
            }
            reading = document
            return .handled
        })
        .sheet(item: $reading) { document in
            NavigationStack {
                LegalDocumentView(document: document)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { reading = nil }
                        }
                    }
            }
        }
    }
}

// MARK: - Consent gate

/// Shown when a session exists for an account nobody agreed to the Terms for.
///
/// In practice that means one path: Sign in with Apple from the "Sign In" side
/// of `AuthView`, which creates an account without ever showing the checkbox.
/// Rather than let that account through unagreed, the app stops here. There is
/// no dismiss and no skip — the only ways out are agreeing or signing out.
struct ConsentGateView: View {
    @Environment(AuthViewModel.self) private var auth

    @State private var attemptedContinue = false

    var body: some View {
        @Bindable var auth = auth

        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 18) {
                BrandLockup(markSize: 52, showTagline: false)

                VStack(spacing: 8) {
                    Text("One last thing")
                        .font(.title2.bold())
                    Text("Before your first game, please review and agree to the terms you're signing up under.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 12) {
                    ForEach(SignupConsent.documents) { document in
                        NavigationLink {
                            LegalDocumentView(document: document)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: document.systemImage)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Brand.primary)
                                    .frame(width: 30, height: 30)
                                    .background(Brand.primary.opacity(0.15),
                                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                Text("Read the \(document.title)")
                                    .font(.subheadline.weight(.medium))
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                LegalConsentCheckbox(consent: $auth.consent,
                                     showsRequirement: attemptedContinue && !auth.consent.isComplete)

                if let errorMessage = auth.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Brand.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    attemptedContinue = true
                    Task {
                        if await auth.acceptConsentGate() { Haptics.success() }
                    }
                } label: {
                    HStack {
                        if auth.isProcessing { ProgressView().tint(.white) }
                        Text("Agree and Continue").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .disabled(auth.isProcessing)

                Button("Sign out instead") {
                    Task { await auth.signOut() }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(24)
            .animation(Motion.snappy, value: attemptedContinue)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.background)
        .tint(Brand.primary)
        .interactiveDismissDisabled()
    }
}
