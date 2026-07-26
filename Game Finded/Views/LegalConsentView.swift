//
//  LegalConsentView.swift
//  Game Finded
//
//  Signup clickwrap with direct access to the documents bundled in the app.
//

import SwiftUI

struct LegalConsentCheckbox: View {
    @Binding var consent: SignupConsent
    var documents: [LegalDocument] = SignupConsent.documents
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
                        .foregroundStyle(
                            consent.agreedToTerms
                                ? Brand.primary
                                : (showsRequirement ? Brand.destructive : Brand.secondary)
                        )
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(consent.agreedToTerms ? "Agreed" : "Not agreed")
                .accessibilityAddTraits(consent.agreedToTerms ? [.isSelected] : [])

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
                LegalDocumentView(document: document)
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
