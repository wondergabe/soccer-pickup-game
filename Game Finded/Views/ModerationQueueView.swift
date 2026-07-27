//
//  ModerationQueueView.swift
//  Game Finded
//
//  Server-authorized safety review queue. Reporter identity is intentionally not
//  part of the queue model or UI.
//

import SwiftUI

struct ModerationQueueView: View {
    @State private var viewModel: ModerationViewModel

    init(service: SafetyServicing? = nil) {
        _viewModel = State(initialValue: ModerationViewModel(service: service))
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView("Loading safety queue…")
            case .unauthorized:
                ContentUnavailableView(
                    "Not authorized",
                    systemImage: "lock.shield",
                    description: Text("Safety moderation access is granted by role on the server.")
                )
            case .error(let message):
                ContentUnavailableView(
                    "Queue unavailable",
                    systemImage: "wifi.exclamationmark",
                    description: Text(message)
                )
            case .loaded:
                queue
            }
        }
        .navigationTitle("Safety review")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .alert("Moderation action failed", isPresented: errorBinding) {
            Button("OK", role: .cancel) { viewModel.actionError = nil }
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var queue: some View {
        List(viewModel.reports) { report in
            NavigationLink {
                ModerationReportDetailView(report: report, viewModel: viewModel)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(report.caseNumber).font(.headline)
                        Spacer()
                        Text(report.severity.rawValue.uppercased())
                            .font(.caption.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.16), in: Capsule())
                    }
                    Text(report.category.title)
                    Text(report.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .overlay {
            if viewModel.reports.isEmpty {
                ContentUnavailableView("Queue clear", systemImage: "checkmark.shield")
            }
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )
    }
}

private struct ModerationReportDetailView: View {
    let report: ModerationReport
    let viewModel: ModerationViewModel
    @State private var showsAction = false

    var body: some View {
        List {
            Section("Report") {
                LabeledContent("Case", value: report.caseNumber)
                LabeledContent("Status", value: report.status.title)
                LabeledContent("Severity", value: report.severity.rawValue.uppercased())
                LabeledContent("Subject", value: report.subjectType.title)
                LabeledContent("Category", value: report.category.title)
                if report.immediateDanger {
                    Label("Reporter selected immediate danger", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
            Section("Reporter statement") {
                Text(report.description)
                    .textSelection(.enabled)
            }
            Section {
                if report.assignedModeratorID == nil {
                    Button("Claim this review") {
                        Task { await viewModel.claim(report) }
                    }
                } else {
                    Label("Review assigned", systemImage: "person.badge.shield.checkmark")
                        .foregroundStyle(.secondary)
                }
                Button("Apply proportionate action") {
                    showsAction = true
                }
            } footer: {
                Text("Raw report count alone is not a finding. Consider severity, credibility, context, prior substantiated incidents, and retaliation risk.")
            }
        }
        .navigationTitle(report.caseNumber)
        .sheet(isPresented: $showsAction) {
            ModerationActionSheet(report: report) { draft in
                await viewModel.apply(draft, to: report)
                return viewModel.actionError == nil
            }
        }
    }
}

private struct ModerationActionSheet: View {
    let report: ModerationReport
    let onSubmit: (ModerationActionDraft) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var type: ModerationActionType = .warning
    @State private var scope: ModerationScope = .social
    @State private var reasonCode = ""
    @State private var internalRationale = ""
    @State private var userVisibleReason = ""
    @State private var isInterim = false
    @State private var endsAt = Date().addingTimeInterval(86_400)
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Action") {
                    Picker("Type", selection: $type) {
                        ForEach(ModerationActionType.allCases) { action in
                            Text(action.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                                .tag(action)
                        }
                    }
                    .onChange(of: type) { _, action in
                        scope = action.requiredScope ?? scope
                    }
                    Picker("Scope", selection: $scope) {
                        ForEach(ModerationScope.allCases) { scope in
                            Text(scope.rawValue.capitalized).tag(scope)
                        }
                    }
                    .disabled(type.requiredScope != nil)
                    Toggle("Interim action", isOn: $isInterim)
                    if isInterim {
                        DatePicker("Expires", selection: $endsAt, in: Date()...)
                    }
                }
                Section("Structured reason") {
                    TextField("Reason code", text: $reasonCode)
                        .textInputAutocapitalization(.never)
                }
                Section("Private audit rationale") {
                    TextEditor(text: $internalRationale)
                        .frame(minHeight: 120)
                }
                Section("Account-facing explanation") {
                    TextEditor(text: $userVisibleReason)
                        .frame(minHeight: 90)
                }
                Section {
                    Text("Actions that prevent joining, hosting, or account use create an explicit review task for affected paid future bookings. They do not silently delete reservations.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Moderation action")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        Task {
                            isSubmitting = true
                            if await onSubmit(draft) { dismiss() }
                            isSubmitting = false
                        }
                    }
                    .disabled(isSubmitting || draft.validationError != nil)
                }
            }
        }
    }

    private var draft: ModerationActionDraft {
        ModerationActionDraft(
            type: type,
            scope: scope,
            reasonCode: reasonCode.trimmingCharacters(in: .whitespacesAndNewlines),
            internalRationale: internalRationale.trimmingCharacters(in: .whitespacesAndNewlines),
            userVisibleReason: userVisibleReason.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            isInterim: isInterim,
            endsAt: isInterim ? endsAt : nil,
            reviewAt: nil
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

private extension ModerationActionType {
    var requiredScope: ModerationScope? {
        switch self {
        case .contentRemoval: .content
        case .hostingHold: .hosting
        case .joinHold: .joining
        case .socialRestriction: .social
        case .temporarySuspension, .permanentBan: .account
        case .facilityRestriction: .facility
        case .educationalMessage, .warning, .noAction: nil
        }
    }
}
