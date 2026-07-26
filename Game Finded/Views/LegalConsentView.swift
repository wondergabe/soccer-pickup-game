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
    var documents: [LegalDocument] = SignupConsent.documents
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
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(consent.agreedToTerms ? "Agreed" : "Not agreed")
                .accessibilityAddTraits(consent.agreedToTerms ? [.isSelected] : [])

                // Rendered from Markdown so the two document names are real
                // links. `environment(\.openURL)` intercepts them so they open
                // the in-app reader instead of Safari.
                LegalInlineText(markdownLabel)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            }
            .sensoryFeedback(.selection, trigger: consent.agreedToTerms)

            if showsRequirement, consent.validationMessage != nil {
                Text(requirementMessage)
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
                PublishedLegalDocumentView(document: document)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Done") { reading = nil }
                        }
                    }
            }
        }
    }

    private var markdownLabel: String {
        let links = documents.map { "[\($0.title)](\($0.url.absoluteString))" }
        return "I agree to the " + links.joined(separator: " and ") + "."
    }

    private var accessibilityLabel: String {
        "I agree to the " + documents.map(\.title).joined(separator: " and ") + "."
    }

    private var requirementMessage: String {
        documents == SignupConsent.documents
            ? SignupConsent.validationMessage
            : "Please agree to the required updated document\(documents.count == 1 ? "" : "s") to continue."
    }
}

// MARK: - Consent gate

/// Shown when an authenticated account is missing a required acceptance, or a
/// published material update requires fresh assent. There is no dismiss or
/// skip: normal use resumes only after the server records acceptance.
struct ConsentGateView: View {
    @Environment(AuthViewModel.self) private var auth
    let legalCenter: LegalCenterViewModel
    let requiredPublications: [LegalDocumentPublication]

    @State private var attemptedContinue = false
    @State private var consent = SignupConsent()

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 18) {
                BrandLockup(markSize: 52, showTagline: false)

                if AppLegal.usesSimulatedCounselApproval {
                    Label(
                        "PRE-LAUNCH LEGAL SIMULATION — no acceptance is written to production.",
                        systemImage: "testtube.2"
                    )
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.warning)
                    .multilineTextAlignment(.center)
                }

                VStack(spacing: 8) {
                    Text("One last thing")
                        .font(.title2.bold())
                    Text("Please review and affirmatively accept the updated documents before continuing.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 12) {
                    ForEach(requiredPublications) { publication in
                        NavigationLink {
                            LegalDocumentView(
                                document: publication.document,
                                publication: publication
                            )
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: publication.document.systemImage)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Brand.primary)
                                    .frame(width: 30, height: 30)
                                    .background(Brand.primary.opacity(0.15),
                                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                Text("Read the \(publication.document.title)")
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

                LegalConsentCheckbox(
                    consent: $consent,
                    documents: requiredPublications.map(\.document),
                    showsRequirement: attemptedContinue && !consent.isComplete
                )

                if let errorMessage = legalCenter.actionError {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Brand.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    attemptedContinue = true
                    Task {
                        guard consent.isComplete else {
                            Haptics.warning()
                            return
                        }
                        if await legalCenter.acceptRequiredDocuments() {
                            consent = SignupConsent()
                            Haptics.success()
                        }
                    }
                } label: {
                    HStack {
                        if case .loading = legalCenter.state {
                            ProgressView().tint(.white)
                        }
                        Text("Agree and Continue").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .disabled({
                    if case .loading = legalCenter.state { true } else { false }
                }())

                WindDownActions()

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

// MARK: - Wind-down access

/// Normal gameplay stays unavailable when publication cannot be verified, while
/// paid-booking, receipt, deletion, and sign-out paths remain reachable.
struct LegalWindDownView: View {
    @Environment(AuthViewModel.self) private var auth
    let blockers: [LegalPublicationBlocker]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "doc.badge.clock")
                    .font(.system(size: 44))
                    .foregroundStyle(Brand.warning)

                VStack(spacing: 8) {
                    Text("Legal review in progress")
                        .font(.title2.bold())
                    Text("Normal gameplay is paused because the approved legal document set could not be verified. Your existing account remains available for required wind-down actions.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                #if DEBUG
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(blockers) { blocker in
                        Label(blocker.message, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                #endif

                WindDownActions()

                Button("Sign Out", role: .destructive) {
                    Task { await auth.signOut() }
                }
            }
            .padding(24)
        }
        .background(Brand.background)
        .navigationTitle("Account Access")
    }
}

private struct WindDownActions: View {
    @State private var gamesViewModel = GamesViewModel()

    var body: some View {
        VStack(spacing: 10) {
            NavigationLink {
                MyGamesView(viewModel: gamesViewModel)
                    .task { await gamesViewModel.load() }
            } label: {
                actionLabel("View or cancel bookings", systemImage: "calendar")
            }
            NavigationLink {
                PaymentHistoryView()
            } label: {
                actionLabel("View receipts", systemImage: "creditcard")
            }
            NavigationLink {
                AccountDeletionView()
            } label: {
                actionLabel("Request account deletion", systemImage: "person.crop.circle.badge.minus")
            }
        }
        .buttonStyle(.plain)
    }

    private func actionLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(Brand.primary)
                .frame(width: 28)
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 14))
    }
}
