//
//  ApplyHostSheet.swift
//  Game Finded
//
//  The "Apply to be a Host" flow. Collects the host requirements — contact,
//  location (for regional game matching), experience/frequency, and the required
//  eligibility + legal agreements — into a `HostApplicationDraft`, then hands the
//  completed draft to the caller's async `onSubmit`. Does no I/O itself.
//
//  The experience is built to feel like an achievement: a progress bar fills as
//  requirements are met, each completed step ticks a success haptic, the submit CTA
//  always tells you what's left, and a confetti celebration lands on success.
//

import SwiftUI

struct ApplyHostSheet: View {
    /// Submits the completed draft. Returns `true` on success so the sheet can show
    /// its celebration and then dismiss.
    var onSubmit: (HostApplicationDraft) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var draft = HostApplicationDraft()
    @State private var isSaving = false
    @State private var attemptedSubmit = false
    @State private var showError = false
    @State private var submitted = false
    @State private var showConfetti = false

    var body: some View {
        NavigationStack {
            Group {
                #if DEBUG
                applicationContent
                #else
                ContentUnavailableView(
                    "Host applications paused",
                    systemImage: "doc.badge.clock",
                    description: Text(HostAgreements.publicationBlocker)
                )
                #endif
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !submitted {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
            .alert("Couldn't submit", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Something went wrong sending your application. You may already have one pending — try again in a moment.")
            }
        }
    }

    private var applicationContent: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            form
            if submitted { successOverlay.transition(.opacity) }
        }
    }

    // MARK: - Form

    private var form: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                progressCard
                responsibilitiesCard
                aboutYouCard
                experienceCard
                agreementsCard
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { submitBar }
        .sensoryFeedback(trigger: draft.completedCount) { old, new in
            new > old ? .success : nil   // a satisfying tick each time a step lands
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Brand.iconGradient).frame(width: 76, height: 76)
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
            }
            .softCardShadow()
            Text("Become a host")
                .font(.system(size: 28, weight: .heavy)).tracking(-0.4)
            Text("Claim open field slots and run pickup games your way. Tell us about you and agree to a few basics — we'll review and get you hosting.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
        }
        .padding(.top, 4)
    }

    // MARK: Progress

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(progressHeadline)
                    .font(.headline)
                Spacer()
                Text("\(draft.completedCount)/\(draft.requirements.count)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Brand.primary)
                    .contentTransition(.numericText())
            }
            progressBar
            Text(progressSubtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .card()
        .animation(Motion.spring, value: draft.completedCount)
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.line)
                Capsule()
                    .fill(Brand.iconGradient)
                    .frame(width: max(10, geo.size.width * draft.progress))
            }
        }
        .frame(height: 10)
        .animation(Motion.spring, value: draft.progress)
    }

    private var progressHeadline: String {
        draft.isComplete ? "Ready to submit" : "Application progress"
    }

    private var progressSubtitle: String {
        switch draft.completedCount {
        case 0: "Let's get you set up."
        case draft.requirements.count: "Everything checks out — send it in! 🎉"
        default: "Nice — keep going, you're almost there."
        }
    }

    // MARK: What hosts do

    private var responsibilitiesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("What you're signing up for", systemImage: "list.bullet.clipboard.fill")
            ForEach(HostAgreements.responsibilities, id: \.self) { item in
                Label {
                    Text(item).font(.subheadline)
                } icon: {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Brand.primary)
                }
            }
        }
        .padding(18)
        .card()
    }

    // MARK: About you (contact + area)

    private var aboutYouCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("About you", systemImage: "person.fill")

            fieldLabel("Phone", isMet: draft.requirements[0].isMet)
            themedField {
                TextField("Where we can reach you", text: $draft.phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }

            fieldLabel("Your area", isMet: draft.requirements[1].isMet)
            themedField {
                TextField("City", text: $draft.city)
                    .textContentType(.addressCity)
            }
            themedField {
                TextField("ZIP / postal code", text: $draft.postalCode)
                    .textContentType(.postalCode)
            }
            Text("We use your area to send you games in your region. City or ZIP is enough.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .card()
    }

    // MARK: Experience

    private var experienceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Your experience", systemImage: "star.fill")

            fieldLabel("Your pitch", isMet: draft.trimmedPitch.count >= HostApplicationDraft.minPitchLength)
            themedField {
                TextField("e.g. I've run weekly 6v6 games for 2 years…",
                          text: $draft.pitch, axis: .vertical)
                    .lineLimit(4...8)
            }

            fieldLabel("How often you'd host", isMet: draft.frequency != nil)
            VStack(spacing: 0) {
                ForEach(Array(HostingFrequency.allCases.enumerated()), id: \.element) { index, freq in
                    frequencyRow(freq)
                    if index < HostingFrequency.allCases.count - 1 {
                        Divider().padding(.leading, 4)
                    }
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 14)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(18)
        .card()
    }

    private func frequencyRow(_ freq: HostingFrequency) -> some View {
        Button {
            draft.frequency = freq
            Haptics.tap()
        } label: {
            HStack {
                Text(freq.label)
                    .font(.subheadline.weight(draft.frequency == freq ? .semibold : .regular))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: draft.frequency == freq ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(draft.frequency == freq ? Brand.primary : Brand.secondary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 11)
        }
        .buttonStyle(.plain)
    }

    // MARK: Agreements

    private var agreementsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardTitle("Almost done", systemImage: "checkmark.shield.fill")

            agreementToggle("I'm 18 years or older", isOn: $draft.isAdult)

            Divider()
            DisclosureGroup {
                Text(HostAgreements.codeOfConduct)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            } label: {
                Text("Read the Host Code of Conduct")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Brand.primary)
            }
            agreementToggle("I agree to the Host Code of Conduct", isOn: $draft.agreedConduct)

            Divider()
            DisclosureGroup {
                Text(HostAgreements.liabilityWaiver)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            } label: {
                Text("Read the Host Liability Waiver")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Brand.primary)
            }
            agreementToggle("I accept the Host Liability Waiver", isOn: $draft.agreedLiability)
        }
        .padding(18)
        .card()
    }

    private func agreementToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).font(.subheadline)
        }
        .tint(Brand.primary)
        .sensoryFeedback(.selection, trigger: isOn.wrappedValue)
    }

    // MARK: - Submit bar

    private var submitBar: some View {
        VStack(spacing: 8) {
            if !draft.isComplete, let message = draft.validationMessage {
                Label(message, systemImage: "arrow.right.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(attemptedSubmit ? Brand.warning : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            Button(action: submit) {
                Group {
                    if isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Text(draft.isComplete ? "Submit application" : "Complete to submit")
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(.white)
                .background(draft.isComplete ? Brand.primary : Brand.secondary,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableCardStyle())
            .disabled(isSaving)
            .pulsingGlow(active: draft.isComplete && !isSaving)
            .animation(Motion.spring, value: draft.isComplete)
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    // MARK: - Success celebration

    private var successOverlay: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            VStack(spacing: 20) {
                ZStack {
                    Circle().fill(Brand.primary.opacity(0.15)).frame(width: 128, height: 128)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 96, weight: .bold))
                        .foregroundStyle(Brand.primary)
                        .symbolEffect(.bounce, value: submitted)
                }
                VStack(spacing: 8) {
                    Text("You're in the queue!")
                        .font(.system(size: 26, weight: .heavy)).tracking(-0.3)
                    Text("Nice work — your host application is in. We'll review it and email you within a few days. Then it's game on. ⚽️")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .foregroundStyle(.white)
                        .background(Brand.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressableCardStyle())
                .padding(.horizontal, 32)
                .padding(.top, 4)
            }
            if showConfetti {
                ConfettiView { showConfetti = false }
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: - Bits

    private func cardTitle(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.headline)
            .foregroundStyle(.primary)
    }

    private func fieldLabel(_ title: String, isMet: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if isMet {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Brand.primary)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.snappy, value: isMet)
    }

    private func themedField<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Actions

    private func submit() {
        guard draft.isComplete else {
            attemptedSubmit = true
            Haptics.warning()
            withAnimation(Motion.spring) {}   // nudge the hint into view
            return
        }
        Task {
            isSaving = true
            defer { isSaving = false }
            if await onSubmit(draft) {
                HapticEngine.shared.playCelebration()
                withAnimation(Motion.gentleSpring) {
                    submitted = true
                    showConfetti = true
                }
            } else {
                Haptics.warning()
                showError = true
            }
        }
    }
}
