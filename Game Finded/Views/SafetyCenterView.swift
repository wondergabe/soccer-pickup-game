//
//  SafetyCenterView.swift
//  Game Finded
//
//  Player safety hub: contextual subject picker, private report receipts, personal
//  blocks, appeal access, standards, guidelines, and moderator queue entry.
//

import SwiftUI

struct SafetyCenterView: View {
    @State private var viewModel: SafetyCenterViewModel
    let onBoundaryChanged: @MainActor @Sendable () async -> Void

    init(
        service: SafetyServicing? = nil,
        onBoundaryChanged: @escaping @MainActor @Sendable () async -> Void = {}
    ) {
        _viewModel = State(initialValue: SafetyCenterViewModel(service: service))
        self.onBoundaryChanged = onBoundaryChanged
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    SafetyReportSubjectPickerView(
                        subjects: viewModel.reportableSubjects,
                        onBoundaryChanged: onBoundaryChanged
                    )
                } label: {
                    Label("Report a safety concern", systemImage: "exclamationmark.bubble.fill")
                }
                NavigationLink {
                    SafetyGuidelinesView()
                } label: {
                    Label("Emergency and safety guidance", systemImage: "cross.case.fill")
                }
                NavigationLink {
                    CommunityStandardsView()
                } label: {
                    Label("Community Standards", systemImage: "person.3.fill")
                }
            } footer: {
                Text("If anyone is in immediate danger, contact emergency services first. kickr reports do not dispatch help.")
            }

            if !viewModel.receipts.isEmpty {
                Section("My reports") {
                    ForEach(viewModel.receipts) { receipt in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(receipt.caseNumber).font(.headline)
                            Text(receipt.status.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(receipt.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section("Blocked players") {
                if viewModel.blocks.isEmpty {
                    Text("No blocked players")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.blocks) { block in
                        HStack {
                            Image(systemName: "person.crop.circle.badge.xmark")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading) {
                                Text(block.displayName ?? "Blocked player")
                                Text("Blocked \(block.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Unblock") {
                                Task {
                                    await viewModel.unblock(userID: block.blockedUserID)
                                    if !viewModel.blockedUserIDs.contains(block.blockedUserID) {
                                        await onBoundaryChanged()
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            if !viewModel.appealableActions.isEmpty {
                Section("Appeals") {
                    ForEach(viewModel.appealableActions) { action in
                        NavigationLink {
                            ModerationAppealView(action: action, viewModel: viewModel)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Appeal \(action.type.rawValue.replacingOccurrences(of: "_", with: " "))")
                                if let deadline = action.appealDeadline {
                                    Text("Submit by \(deadline.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            if viewModel.canModerate {
                Section("Safety operations") {
                    NavigationLink {
                        ModerationQueueView()
                    } label: {
                        Label("Safety review queue", systemImage: "checkmark.shield.fill")
                    }
                }
            }

            if case .error(let message) = viewModel.state {
                Section {
                    ContentUnavailableView(
                        "Safety settings unavailable",
                        systemImage: "wifi.exclamationmark",
                        description: Text(message)
                    )
                }
            }
        }
        .navigationTitle("Help & Safety")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .alert("Safety action failed", isPresented: errorBinding) {
            Button("OK", role: .cancel) { viewModel.actionError = nil }
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )
    }
}

private struct SafetyReportSubjectPickerView: View {
    let subjects: [ReportableSafetySubject]
    let onBoundaryChanged: @MainActor @Sendable () async -> Void

    var body: some View {
        List {
            Section {
                Text(SafetyCopy.confidentiality)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if subjects.isEmpty {
                ContentUnavailableView(
                    "No recent context",
                    systemImage: "person.text.rectangle",
                    description: Text("Open a game, facility, host, or roster player to submit a contextual report.")
                )
            } else {
                ForEach(groupedSubjectTypes, id: \.self) { type in
                    Section(type.title) {
                        ForEach(subjects.filter { $0.subjectType == type }) { subject in
                            NavigationLink {
                                SafetyReportView(
                                    context: subject.context,
                                    onBoundaryChanged: onBoundaryChanged
                                )
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(subject.displayName)
                                    if let subtitle = subject.subtitle {
                                        Text(subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("What concerns you?")
    }

    private var groupedSubjectTypes: [SafetySubjectType] {
        SafetySubjectType.allCases.filter { type in
            subjects.contains { $0.subjectType == type }
        }
    }
}

private struct ModerationAppealView: View {
    let action: ModerationAction
    let viewModel: SafetyCenterViewModel
    @State private var statement = ""

    var body: some View {
        Form {
            Section("Account action") {
                Text(action.userVisibleReason ?? "A material account restriction was applied.")
                if let deadline = action.appealDeadline {
                    LabeledContent("Appeal deadline", value: deadline.formatted(date: .abbreviated, time: .omitted))
                }
            }
            Section {
                TextEditor(text: $statement)
                    .frame(minHeight: 170)
                    .accessibilityLabel("Additional appeal context")
            } header: {
                Text("Additional context")
            } footer: {
                Text("Do not include another person's private information. The original reporter's identity and private evidence are not part of this appeal form.")
            }
            Button("Submit appeal") {
                Task { await viewModel.submitAppeal(actionID: action.id, statement: statement) }
            }
            .disabled(statement.trimmingCharacters(in: .whitespacesAndNewlines).count < 20)
        }
        .navigationTitle("Appeal")
        .navigationBarTitleDisplayMode(.inline)
    }
}
