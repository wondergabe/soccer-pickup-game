//
//  AccountDeletionView.swift
//  Game Finded
//
//  In-app account-deletion entry point and durable request status.
//

import SwiftUI

struct AccountDeletionView: View {
    @State private var viewModel = AccountDeletionViewModel()
    @State private var confirmsRequest = false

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
        .alert("Request account deletion?", isPresented: $confirmsRequest) {
            Button("Cancel", role: .cancel) {}
            Button("Submit Request", role: .destructive) {
                Task { await viewModel.requestDeletion() }
            }
        } message: {
            Text("Future paid reservations must be resolved explicitly; submitting this request will not silently remove or forfeit them.")
        }
        .alert(
            "Request not submitted",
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
                if AppLegal.usesSimulatedCounselApproval {
                    Label(
                        "PRE-LAUNCH SIMULATION — this does not delete a production account.",
                        systemImage: "testtube.2"
                    )
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.warning)
                    .padding(14)
                    .background(
                        Brand.warning.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                }

                if let request = viewModel.request {
                    requestStatus(request)
                }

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
                        "Future paid reservations",
                        systemImage: "calendar.badge.exclamationmark",
                        text: policy.reservationSummary
                    )
                    policySection(
                        "Expected completion",
                        systemImage: "clock",
                        text: policy.completionTiming
                    )

                    if !policy.isPublicationReady {
                        Label(
                            "The deletion and retention policy is awaiting legal approval; production publication remains blocked.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(Brand.warning)
                        .padding(14)
                        .background(
                            Brand.warning.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                    }
                }

                if viewModel.request == nil {
                    Button(role: .destructive) {
                        confirmsRequest = true
                    } label: {
                        HStack {
                            if viewModel.isRequesting { ProgressView() }
                            Text("Request Account Deletion")
                                .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isRequesting)
                }
            }
            .padding(20)
        }
    }

    private func requestStatus(_ request: AccountDeletionRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(request.status.title, systemImage: "checkmark.circle")
                .font(.headline)
            Text(request.userVisibleStatus)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text("Requested \(request.requestedAt.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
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
}
