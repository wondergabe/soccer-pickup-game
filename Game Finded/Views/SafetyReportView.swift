//
//  SafetyReportView.swift
//  Game Finded
//
//  Contextual private-report flow with emergency guidance, structured reasons,
//  narrative, optional incident time, block choice, review, and confirmation.
//

import SwiftUI

struct SafetyReportView: View {
    @State private var viewModel: SafetyReportViewModel
    @State private var includesIncidentTime = false
    @State private var showsReview = false
    let onBoundaryChanged: @MainActor @Sendable () async -> Void

    init(
        context: SafetyReportContext,
        service: SafetyServicing? = nil,
        onBoundaryChanged: @escaping @MainActor @Sendable () async -> Void = {}
    ) {
        _viewModel = State(initialValue: SafetyReportViewModel(context: context, service: service))
        self.onBoundaryChanged = onBoundaryChanged
    }

    var body: some View {
        Group {
            if let receipt = viewModel.receipt {
                confirmation(receipt)
            } else {
                reportForm
            }
        }
        .background(Brand.background)
        .navigationTitle("Private report")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Contact emergency services first", isPresented: emergencyBinding) {
            Button("I'm safe—continue") {
                viewModel.acknowledgeEmergencyGuidance()
                showsReview = true
            }
            Button("Go back", role: .cancel) {
                viewModel.dismissEmergencyGuidance()
            }
        } message: {
            Text(SafetyCopy.emergencyGuidance)
        }
        .confirmationDialog(
            "Submit this private report?",
            isPresented: $showsReview,
            titleVisibility: .visible
        ) {
            Button("Submit report") {
                Task {
                    let requestedBlock = viewModel.draft.shouldBlockSubject
                    await viewModel.submit()
                    if viewModel.receipt != nil, requestedBlock {
                        await onBoundaryChanged()
                    }
                }
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text(reviewSummary)
        }
        .alert("Couldn't submit report", isPresented: errorBinding) {
            Button("OK", role: .cancel) { viewModel.actionError = nil }
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var reportForm: some View {
        @Bindable var form = viewModel
        return Form {
            Section {
                Label(SafetyCopy.confidentiality, systemImage: "lock.shield.fill")
                    .font(.subheadline)
                    .foregroundStyle(Brand.primary)
                    .accessibilityElement(children: .combine)
                Toggle("Is anyone in immediate danger?", isOn: $form.immediateDanger)
                    .tint(.red)
            }

            Section("What are you reporting?") {
                LabeledContent(viewModel.context.subjectType.title) {
                    Text(viewModel.context.subjectDisplayName)
                        .foregroundStyle(.secondary)
                }
                Picker("Reason", selection: $form.category) {
                    ForEach(viewModel.availableCategories) { category in
                        Text(category.title).tag(category)
                    }
                }
            }

            Section {
                TextEditor(text: $form.narrative)
                    .frame(minHeight: 150)
                    .accessibilityLabel("What happened")
            } header: {
                Text("What happened?")
            } footer: {
                Text(viewModel.category.prompt)
            }

            Section {
                Toggle("Include approximate incident time", isOn: $includesIncidentTime)
                    .onChange(of: includesIncidentTime) { _, includes in
                        viewModel.occurredAt = includes ? Date() : nil
                    }
                if includesIncidentTime {
                    DatePicker(
                        "Approximate time",
                        selection: Binding(
                            get: { viewModel.occurredAt ?? Date() },
                            set: { viewModel.occurredAt = $0 }
                        ),
                        in: ...Date()
                    )
                }
            }

            if viewModel.canBlock {
                Section {
                    Toggle("Also block this person", isOn: $form.shouldBlockSubject)
                        .tint(Brand.primary)
                } footer: {
                    Text("Blocking is private. It limits future discovery and interaction but does not cancel either person's existing paid booking.")
                }
            }

            Section {
                NavigationLink("Read Community Standards") {
                    CommunityStandardsView()
                }
                NavigationLink("Read Safety Guidelines") {
                    SafetyGuidelinesView()
                }
            }

            Section {
                Button {
                    if viewModel.prepareForReview() {
                        showsReview = true
                    }
                } label: {
                    HStack {
                        Spacer()
                        if viewModel.isSubmitting {
                            ProgressView().padding(.trailing, 6)
                        }
                        Text("Review report").fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(viewModel.isSubmitting)
            } footer: {
                Text("Submitting a report does not contact emergency responders and does not guarantee a particular outcome.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func confirmation(_ receipt: SafetyReportReceipt) -> some View {
        ContentUnavailableView {
            Label("Report received", systemImage: "checkmark.shield.fill")
                .foregroundStyle(Brand.primary)
        } description: {
            VStack(spacing: 8) {
                Text("Case \(receipt.caseNumber)")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("You can check the limited status from Help & Safety. We won't share your identity or private report details with the subject.")
            }
        } actions: {
            NavigationLink("View Community Standards") {
                CommunityStandardsView()
            }
            .buttonStyle(.bordered)
        }
        .accessibilityElement(children: .contain)
    }

    private var reviewSummary: String {
        var lines = [
            "\(viewModel.context.subjectType.title): \(viewModel.context.subjectDisplayName)",
            "Reason: \(viewModel.category.title)"
        ]
        if viewModel.shouldBlockSubject {
            lines.append("This person will also be blocked.")
        }
        lines.append("Your identity and report details stay private from the subject.")
        return lines.joined(separator: "\n")
    }

    private var emergencyBinding: Binding<Bool> {
        Binding(
            get: { viewModel.showsEmergencyGuidance },
            set: { if !$0 { viewModel.dismissEmergencyGuidance() } }
        )
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )
    }
}
