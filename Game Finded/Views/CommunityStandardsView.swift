//
//  CommunityStandardsView.swift
//  Game Finded
//
//  Public, readable community rules and practical safety guidance referenced by
//  reporting and enforcement surfaces.
//

import SwiftUI

struct CommunityStandardsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "person.3.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Brand.primary)
                        .accessibilityHidden(true)
                    Text("Community Standards")
                        .font(.largeTitle.bold())
                    Text("Everyone deserves a game that is welcoming, reliable, and safe.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                ForEach(CommunityStandard.allCases) { standard in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(standard.title)
                            .font(.headline)
                        Text(standard.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                    .accessibilityElement(children: .combine)
                }

                Text("Reports are reviewed in context. A report is not automatically treated as proven, and ordinary disagreements about skill or competitive style are not moderation issues unless they involve prohibited conduct or safety.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .card()
            }
            .padding()
        }
        .background(Brand.background)
        .navigationTitle("Standards")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SafetyGuidelinesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label("Safety at pickup games", systemImage: "shield.lefthalf.filled")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Brand.primary)

                guidanceCard(
                    title: "Immediate danger",
                    text: SafetyCopy.emergencyGuidance,
                    systemImage: "phone.fill",
                    tint: .red
                )
                guidanceCard(
                    title: "Move to safety first",
                    text: "Leave the field or interaction if you can do so safely. You never need to confront or contact the person you report.",
                    systemImage: "figure.walk.departure",
                    tint: .orange
                )
                guidanceCard(
                    title: "Report privately",
                    text: SafetyCopy.confidentiality,
                    systemImage: "lock.shield.fill",
                    tint: Brand.primary
                )
                guidanceCard(
                    title: "Share only what is needed",
                    text: "Include the game, approximate time, and what happened. Do not submit diagnoses, medical records, passwords, or evidence you are not authorized to share.",
                    systemImage: "doc.text.magnifyingglass",
                    tint: .blue
                )

                Text(SafetyCopy.noGuarantee)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .card()
            }
            .padding()
        }
        .background(Brand.background)
        .navigationTitle("Safety Guidelines")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guidanceCard(
        title: String,
        text: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}
