//
//  AccountDeletionView.swift
//  Game Finded
//
//  Immediate, self-service account deletion.
//

import SwiftUI

struct AccountDeletionView: View {
    @Environment(AuthViewModel.self) private var auth
    @State private var viewModel = AccountDeletionViewModel()
    @State private var confirmsDeletion = false

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView("Loading deletion information…")
            case .error(let message):
                ContentUnavailableView {
                    Label("Deletion information unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await viewModel.load() } }
                }
            case .loaded:
                content
            }
        }
        .background(Brand.background)
        .navigationTitle("Delete Account")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .alert("Delete your account?", isPresented: $confirmsDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Account", role: .destructive) {
                Task {
                    if await viewModel.deleteAccount() {
                        await auth.signOut()
                    }
                }
            }
        } message: {
            Text("This permanently disables your account and signs you out. Future games you host are cancelled and refunded; your own future reservations are cancelled under the Refund Policy. This cannot be undone.")
        }
        .alert(
            "Account not deleted",
            isPresented: Binding(
                get: { viewModel.actionError != nil },
                set: { if !$0 { viewModel.actionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let policy = viewModel.policy {
                    policySection(
                        "What is deleted",
                        systemImage: "trash",
                        text: policy.deletionSummary
                    )
                    policySection(
                        "What may be retained",
                        systemImage: "archivebox",
                        text: policy.retentionSummary
                    )
                    policySection(
                        "Future games and reservations",
                        systemImage: "calendar.badge.exclamationmark",
                        text: policy.reservationSummary
                    )
                    policySection(
                        "Expected completion",
                        systemImage: "clock",
                        text: policy.completionTiming
                    )
                }

                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink {
                        LegalDocumentView(document: .privacyPolicy)
                    } label: {
                        legalDocumentRow(.privacyPolicy)
                    }
                    .buttonStyle(.plain)

                    Divider().padding(.leading, 44)

                    NavigationLink {
                        LegalDocumentView(document: .refundPolicy)
                    } label: {
                        legalDocumentRow(.refundPolicy)
                    }
                    .buttonStyle(.plain)
                }
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 16))

                Button(role: .destructive) {
                    confirmsDeletion = true
                } label: {
                    HStack {
                        if viewModel.isDeleting { ProgressView() }
                        Text("Delete Account")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isDeleting)
            }
            .padding(20)
        }
    }

    private func policySection(_ title: String, systemImage: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func legalDocumentRow(_ document: LegalDocument) -> some View {
        HStack(spacing: 12) {
            Image(systemName: document.systemImage)
                .foregroundStyle(Brand.primary)
                .frame(width: 24)
            Text("Review \(document.title)")
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .contentShape(Rectangle())
    }
}
