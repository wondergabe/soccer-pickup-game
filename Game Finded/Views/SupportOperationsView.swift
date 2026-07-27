import SwiftUI

struct SupportOperationsView: View {
    @State private var viewModel = SupportOperationsViewModel()

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView()
            case .error(let message):
                ContentUnavailableView {
                    Label("Support queue unavailable", systemImage: "lock.shield")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await viewModel.load() } }
                }
            case .loaded:
                queue
            }
        }
        .background(Brand.background)
        .navigationTitle("Support operations")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .alert("Update failed", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var queue: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    metric("\(viewModel.cases.count)", "Open", color: Brand.primary)
                    metric("\(viewModel.urgentCount)", "S0–S1", color: .red)
                    metric("\(viewModel.overdueCount)", "Overdue", color: .orange)
                }

                Picker("Severity", selection: $viewModel.severityFilter) {
                    Text("All").tag(SupportSeverity?.none)
                    ForEach(SupportSeverity.allCases) { severity in
                        Text(severity.label).tag(SupportSeverity?.some(severity))
                    }
                }
                .pickerStyle(.segmented)

                if viewModel.visibleCases.isEmpty {
                    ContentUnavailableView("Queue clear", systemImage: "checkmark.circle")
                } else {
                    ForEach(viewModel.visibleCases) { supportCase in
                        NavigationLink {
                            SupportOperationsCaseView(supportCase: supportCase, viewModel: viewModel)
                        } label: {
                            operationsRow(supportCase)
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
            }
            .padding()
        }
    }

    private func metric(_ value: String, _ label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title2.bold()).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func operationsRow(_ supportCase: SupportOperationsCase) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(supportCase.severity.label)
                    .font(.caption.bold())
                    .foregroundStyle(severityColor(supportCase.severity))
                Text(supportCase.caseNumber)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(supportCase.status.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(supportCase.subject)
                .font(.headline)
                .foregroundStyle(.primary)
            HStack {
                Text(supportCase.category.title)
                Spacer()
                if supportCase.isOverdue {
                    Label("Overdue", systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func severityColor(_ severity: SupportSeverity) -> Color {
        switch severity {
        case .s0, .s1: .red
        case .s2: .orange
        case .s3: Brand.primary
        case .s4: .secondary
        }
    }
}

private struct SupportOperationsCaseView: View {
    let supportCase: SupportOperationsCase
    let viewModel: SupportOperationsViewModel
    @State private var note = ""
    @State private var noteIsVisibleToUser = true

    var body: some View {
        Form {
            Section("Case") {
                LabeledContent("Number", value: supportCase.caseNumber)
                LabeledContent("Severity", value: supportCase.severity.label)
                LabeledContent("Status", value: supportCase.status.label)
                LabeledContent("Team", value: supportCase.assignedTeam)
                if let due = supportCase.firstResponseDueAt {
                    LabeledContent("First response due", value: due.formatted(date: .abbreviated, time: .shortened))
                }
                Text(supportCase.subject).font(.headline)
                Text(supportCase.description)
            }

            Section("Timeline") {
                if viewModel.detailLoading {
                    ProgressView()
                } else if let detail = viewModel.selectedDetail,
                          detail.case.id == supportCase.id {
                    ForEach(detail.events) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(event.eventType.replacingOccurrences(of: "_", with: " ").capitalized)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(event.visibility == "internal" ? "Internal" : "Requester")
                                    .font(.caption.bold())
                                    .foregroundStyle(event.visibility == "internal" ? .orange : Brand.primary)
                            }
                            if let message = event.message, !message.isEmpty {
                                Text(message)
                            }
                            Text("\(event.actorRole.replacingOccurrences(of: "_", with: " ").capitalized) · \(event.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section("Ownership and routing") {
                Button("Assign to me") {
                    Task { await viewModel.perform(.assignToMe, on: currentCase) }
                }
                Button("Escalate") {
                    Task { await viewModel.perform(.escalate, on: currentCase) }
                }
                Picker("Severity", selection: Binding(
                    get: { currentCase.severity },
                    set: { newValue in
                        Task { await viewModel.perform(.setSeverity(newValue), on: currentCase) }
                    }
                )) {
                    ForEach(SupportSeverity.allCases) { severity in
                        Text("\(severity.label) — \(severity.explanation)").tag(severity)
                    }
                }
                Picker("Status", selection: Binding(
                    get: { currentCase.status },
                    set: { newValue in
                        Task { await viewModel.perform(.setStatus(newValue), on: currentCase) }
                    }
                )) {
                    ForEach(SupportCaseStatus.allCases) { status in
                        Text(status.label).tag(status)
                    }
                }
            }

            Section("Add event") {
                Toggle("Visible to requester", isOn: $noteIsVisibleToUser)
                TextField(
                    noteIsVisibleToUser ? "Reply to requester" : "Private internal note",
                    text: $note,
                    axis: .vertical
                )
                .lineLimit(3...8)
                Button("Save event") {
                    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    let action: SupportCaseOperation = noteIsVisibleToUser
                        ? .userMessage(trimmed)
                        : .internalNote(trimmed)
                    Task {
                        await viewModel.perform(action, on: currentCase)
                        note = ""
                    }
                }
                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle(supportCase.caseNumber)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadDetail(caseID: supportCase.id) }
    }

    private var currentCase: SupportOperationsCase {
        viewModel.cases.first { $0.id == supportCase.id } ?? supportCase
    }
}
