//
//  ReconciliationView.swift
//  Game Finded
//
//  Administrator-only Stripe ↔ Supabase exception queue.
//

import SwiftUI

struct ReconciliationView: View {
    @State private var viewModel = ReconciliationViewModel()

    var body: some View {
        @Bindable var viewModel = viewModel

        Group {
            switch viewModel.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .error(let message):
                ContentUnavailableView {
                    Label("Reconciliation unavailable",
                          systemImage: "creditcard.trianglebadge.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await viewModel.load() } }
                }
            case .loaded:
                loadedContent
            }
        }
        .background(Brand.background)
        .navigationTitle("Revenue Assurance")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .alert("Heads up", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var loadedContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                summary

                Picker("Findings", selection: Binding(
                    get: { viewModel.scope },
                    set: { viewModel.scope = $0 }
                )) {
                    ForEach(ReconciliationViewModel.Scope.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .pickerStyle(.segmented)

                if viewModel.visibleFindings.isEmpty {
                    ContentUnavailableView(
                        viewModel.scope == .open ? "Books are balanced" : "No reconciliation runs yet",
                        systemImage: viewModel.scope == .open ? "checkmark.seal.fill" : "clock.arrow.circlepath",
                        description: Text(viewModel.scope == .open
                            ? "There are no payment exceptions requiring attention."
                            : "The nightly job will place its findings here.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else {
                    ForEach(viewModel.visibleFindings) { finding in
                        findingCard(finding)
                    }
                }
            }
            .padding()
        }
        .refreshable { await viewModel.load() }
    }

    private var summary: some View {
        HStack(spacing: 12) {
            summaryTile(value: viewModel.unresolvedCount,
                        label: "Open",
                        systemImage: "tray.full.fill",
                        tint: viewModel.unresolvedCount == 0 ? Brand.primary : Brand.warning)
            summaryTile(value: viewModel.errorCount,
                        label: "Critical",
                        systemImage: "exclamationmark.triangle.fill",
                        tint: viewModel.errorCount == 0 ? Brand.primary : Brand.destructive)
            summaryTile(value: viewModel.recoveredCount,
                        label: "Recovered",
                        systemImage: "arrow.trianglehead.2.clockwise.rotate.90",
                        tint: Brand.assists)
        }
    }

    private func summaryTile(value: Int, label: String, systemImage: String, tint: Color) -> some View {
        VStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
            Text("\(value)")
                .font(.title2.weight(.heavy))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .card()
    }

    private func findingCard(_ finding: ReconciliationFinding) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: finding.systemImage)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(tint(for: finding))
                    .frame(width: 34, height: 34)
                    .background(tint(for: finding).opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(finding.title)
                        .font(.subheadline.weight(.bold))
                    Text("Reconciled \(finding.runDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if finding.resolved {
                    TagChip(text: "Resolved", tint: Brand.primary)
                } else {
                    TagChip(text: finding.severity.uppercased(), tint: tint(for: finding))
                }
            }

            if let detail = finding.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let comparison = finding.amountComparison {
                Text(comparison)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
            }

            Divider()

            Button {
                Task { await viewModel.setResolved(!finding.resolved, finding: finding) }
            } label: {
                Label(
                    finding.resolved ? "Reopen exception" : "Mark resolved",
                    systemImage: finding.resolved ? "arrow.uturn.backward" : "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .foregroundStyle(finding.resolved ? Brand.assists : Brand.primary)
            .disabled(viewModel.changingFindingIds.contains(finding.id))
        }
        .card()
    }

    private func tint(for finding: ReconciliationFinding) -> Color {
        if finding.kind == "recovered" { return Brand.primary }
        return finding.isError ? Brand.destructive : Brand.warning
    }
}
