import SwiftUI

struct HelpSafetyView: View {
    @State private var viewModel: SupportCenterViewModel
    @State private var formRoute: SupportFormRoute?
    @State private var showsEmergencyGuidance = false

    let context: SupportCaseContext
    let onBoundaryChanged: @MainActor @Sendable () async -> Void

    @MainActor
    init(
        context: SupportCaseContext = SupportCaseContext(),
        initialCategory: SupportCategory? = nil,
        onBoundaryChanged: @escaping @MainActor @Sendable () async -> Void = {},
        viewModel: SupportCenterViewModel? = nil
    ) {
        self.context = context
        self.onBoundaryChanged = onBoundaryChanged
        _viewModel = State(initialValue: viewModel ?? SupportCenterViewModel())
        _formRoute = State(initialValue: initialCategory.map {
            SupportFormRoute(category: $0, context: context)
        })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                safetyNotice
                quickActions
                caseHistory
            }
            .padding()
        }
        .background(Brand.background)
        .navigationTitle("Help & Safety")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .sheet(item: $formRoute) { route in
            SupportCaseFormSheet(context: route.context, initialCategory: route.category) { supportCase in
                viewModel.caseWasCreated(supportCase)
            }
        }
        .sheet(isPresented: $showsEmergencyGuidance) {
            EmergencyGuidanceView()
        }
        .alert("Couldn't complete that action", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
    }

    private var safetyNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Immediate danger?", systemImage: "shield.lefthalf.filled.trianglebadge.exclamationmark")
                .font(.headline)
                .foregroundStyle(.red)
            Text("kickr support does not dispatch emergency responders. If anyone is in immediate danger or needs urgent medical help, contact 911 or the appropriate local emergency service first.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("View emergency guidance") {
                showsEmergencyGuidance = true
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityHint("Explains how to contact emergency services before documenting an incident")
        }
        .card()
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How can we help?")
                .font(.title3.bold())

            VStack(spacing: 0) {
                helpButton(
                    "Get help with a game",
                    systemImage: "sportscourt",
                    category: context.matchID == nil ? .cannotFindGame : .hostAbsent
                )
                Divider().padding(.leading, 48)
                helpButton("Payment or refund", systemImage: "creditcard", category: .refundMissing)
                Divider().padding(.leading, 48)
                helpButton("Report a safety concern", systemImage: "shield.fill", category: .otherSafety)
                Divider().padding(.leading, 48)
                helpButton("Account and privacy", systemImage: "person.badge.shield.checkmark", category: .accountAccess)
                Divider().padding(.leading, 48)
                helpButton("Contact support", systemImage: "bubble.left.and.bubble.right", category: .generalQuestion)
            }
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .softCardShadow()
        }
    }

    @ViewBuilder
    private func helpButton(
        _ title: String,
        systemImage: String,
        category: SupportCategory
    ) -> some View {
        if category == .otherSafety {
            NavigationLink {
                if let matchID = context.matchID {
                    SafetyReportView(context: SafetyReportContext(
                        subjectType: .game,
                        subjectID: matchID,
                        subjectDisplayName: context.matchDisplay ?? "This game",
                        matchID: matchID,
                        source: .gameDetail
                    ))
                } else {
                    SafetyCenterView(onBoundaryChanged: onBoundaryChanged)
                }
            } label: {
                helpLabel(title, systemImage: systemImage)
            }
            .buttonStyle(.plain)
        } else {
            Button {
                Haptics.tap()
                formRoute = SupportFormRoute(category: category, context: context)
            } label: {
                helpLabel(title, systemImage: systemImage)
            }
            .buttonStyle(.plain)
        }
    }

    private func helpLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .foregroundStyle(Brand.primary)
                .frame(width: 24)
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding()
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var caseHistory: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your cases")
                .font(.title3.bold())

            switch viewModel.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding()
            case .error(let message):
                ContentUnavailableView {
                    Label("Couldn't load cases", systemImage: "exclamationmark.bubble")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await viewModel.load() } }
                }
            case .loaded:
                if viewModel.cases.isEmpty {
                    Text("No cases yet. New requests and their updates will appear here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                } else {
                    ForEach(viewModel.cases) { supportCase in
                        NavigationLink {
                            SupportCaseDetailView(supportCase: supportCase, viewModel: viewModel)
                        } label: {
                            SupportCaseRow(supportCase: supportCase)
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
            }
        }
    }
}

private struct SupportFormRoute: Identifiable {
    let id = UUID()
    let category: SupportCategory
    let context: SupportCaseContext
}

private struct SupportCaseRow: View {
    let supportCase: SupportCase

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(supportCase.caseNumber)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(supportCase.status.label)
                    .font(.caption.bold())
                    .foregroundStyle(supportCase.status.isFinal ? .secondary : Brand.primary)
            }
            Text(supportCase.subject)
                .font(.headline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(supportCase.updatedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(supportCase.caseNumber), \(supportCase.subject), \(supportCase.status.label)")
    }
}

struct SupportCaseFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: SupportCaseFormViewModel
    let onCreated: (SupportCase) -> Void

    @MainActor
    init(
        context: SupportCaseContext,
        initialCategory: SupportCategory,
        viewModel: SupportCaseFormViewModel? = nil,
        onCreated: @escaping (SupportCase) -> Void
    ) {
        _viewModel = State(initialValue: viewModel ?? SupportCaseFormViewModel(
            context: context,
            initialCategory: initialCategory
        ))
        self.onCreated = onCreated
    }

    var body: some View {
        NavigationStack {
            Form {
                dangerSection
                categorySection
                contextSection
                detailSection
                informationSection
            }
            .navigationTitle("Request help")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(viewModel.isSubmitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(viewModel.isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        Task {
                            await viewModel.submit()
                            if let supportCase = viewModel.submittedCase {
                                Haptics.success()
                                onCreated(supportCase)
                            }
                        }
                    }
                    .disabled(!viewModel.canSubmit)
                }
            }
            .sheet(isPresented: Binding(
                get: { viewModel.showsEmergencyGuidance },
                set: { if !$0 { viewModel.acknowledgeEmergencyGuidance() } }
            )) {
                EmergencyGuidanceView {
                    viewModel.acknowledgeEmergencyGuidance()
                }
            }
            .alert("Couldn't submit", isPresented: Binding(
                get: { viewModel.actionError != nil },
                set: { if !$0 { viewModel.actionError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.actionError ?? "")
            }
            .overlay {
                if let supportCase = viewModel.submittedCase {
                    submissionConfirmation(supportCase)
                }
            }
        }
    }

    private var dangerSection: some View {
        Section {
            Toggle("Is anyone in immediate danger?", isOn: Binding(
                get: { viewModel.immediateDanger },
                set: { viewModel.setImmediateDanger($0) }
            ))
            .tint(.red)
        } footer: {
            Text("Submitting this form does not contact emergency responders.")
        }
    }

    private var categorySection: some View {
        Section("What happened?") {
            Picker("Category", selection: $viewModel.category) {
                Section("Game, payment, and account") {
                    ForEach(SupportCategory.allCases.filter { $0.kind == .service }) { category in
                        Text(category.title).tag(category)
                    }
                }
                Section("Safety and conduct") {
                    ForEach(SupportCategory.allCases.filter { $0.kind == .safety }) { category in
                        Text(category.title).tag(category)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contextSection: some View {
        if viewModel.context.hasAttachedContext {
            Section("Attached context") {
                if let display = viewModel.context.matchDisplay, !display.isEmpty {
                    Label(display, systemImage: "sportscourt")
                }
                if let status = viewModel.context.bookingStatus {
                    LabeledContent("Booking", value: status.replacingOccurrences(of: "_", with: " ").capitalized)
                }
                if let display = viewModel.context.paymentDisplay, !display.isEmpty {
                    Label(display, systemImage: "creditcard")
                }
                Text("Identifiers are sent securely so support can locate the relevant records. Card details are never attached.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var detailSection: some View {
        Section("Details") {
            TextField("Short subject", text: $viewModel.subject)
                .textInputAutocapitalization(.sentences)
                .accessibilityLabel("Case subject")
            TextField(
                "Tell us what happened and what help you need",
                text: $viewModel.details,
                axis: .vertical
            )
            .lineLimit(5...10)
            .accessibilityLabel("Case details")

            DatePicker(
                "When it happened",
                selection: Binding(
                    get: { viewModel.occurredAt ?? Date() },
                    set: { viewModel.occurredAt = $0 }
                ),
                displayedComponents: [.date, .hourAndMinute]
            )

            if viewModel.category == .injuryOrMedicalEvent || viewModel.immediateDanger {
                Picker("Were emergency services contacted?", selection: $viewModel.emergencyServicesContacted) {
                    Text("Not specified").tag(Bool?.none)
                    Text("Yes").tag(Bool?.some(true))
                    Text("No").tag(Bool?.some(false))
                }
            }
        }
    }

    private var informationSection: some View {
        Section {
            Text("Your description, selected category, account ID, and attached game or payment identifiers will be submitted. Support may request more information in the case timeline.")
                .font(.footnote)
        } header: {
            Text("What will be submitted")
        } footer: {
            Text("Do not include passwords, full card numbers, medical records, or information unrelated to this request.")
        }
    }

    private func submissionConfirmation(_ supportCase: SupportCase) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(Brand.primary)
                .accessibilityHidden(true)
            Text("Case received")
                .font(.title2.bold())
            Text(supportCase.caseNumber)
                .font(.title3.monospaced().weight(.semibold))
            Text("You can follow status and user-visible updates in Help & Safety.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(Brand.primary)
        }
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
        .padding()
        .accessibilityElement(children: .combine)
    }
}

struct SupportCaseDetailView: View {
    let supportCase: SupportCase
    let viewModel: SupportCenterViewModel
    @State private var reply = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(supportCase.caseNumber)
                            .font(.subheadline.monospaced().weight(.semibold))
                        Spacer()
                        Text(supportCase.status.label)
                            .font(.caption.bold())
                            .foregroundStyle(supportCase.status.isFinal ? .secondary : Brand.primary)
                    }
                    Text(supportCase.subject).font(.title3.bold())
                    Text("Created \(supportCase.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .card()

                if viewModel.detailLoading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let detail = viewModel.selectedDetail, detail.case.id == supportCase.id {
                    ForEach(detail.events) { event in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(eventLabel(event.type))
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            if let message = event.message {
                                Text(message).font(.body)
                            }
                            Text(event.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }

                if !supportCase.status.isFinal {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Add information").font(.headline)
                        TextField("Message to support", text: $reply, axis: .vertical)
                            .lineLimit(3...6)
                            .textFieldStyle(.roundedBorder)
                        Button("Send message") {
                            Task {
                                if await viewModel.send(message: reply, caseID: supportCase.id) {
                                    reply = ""
                                    Haptics.success()
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.primary)
                        .disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .card()
                }
            }
            .padding()
        }
        .background(Brand.background)
        .navigationTitle("Case detail")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.loadDetail(caseID: supportCase.id) }
    }

    private func eventLabel(_ type: SupportCaseEventType) -> String {
        switch type {
        case .created: "Case received"
        case .statusChanged: "Status update"
        case .userVisibleMessage: "Message from support"
        case .informationRequested: "Information requested"
        case .resolution: "Resolution"
        case .closed: "Case closed"
        case .reopened: "Case reopened"
        }
    }
}

struct EmergencyGuidanceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var onContinue: (() -> Void)?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Image(systemName: "cross.case.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
                Text("Get to a safe place first")
                    .font(.largeTitle.bold())
                Text("If anyone is in immediate danger or needs urgent medical help, contact 911 or the appropriate local emergency service now.")
                    .font(.title3)
                Text("Submitting a report to kickr does not contact emergency responders. Once you are safe, you may return to document what happened.")
                    .foregroundStyle(.secondary)
                Button {
                    guard let url = URL(string: "tel:911") else { return }
                    openURL(url)
                } label: {
                    Label("Call 911", systemImage: "phone.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .accessibilityHint("Opens the Phone app to call emergency services")

                Button("I understand — continue to kickr") {
                    onContinue?()
                    dismiss()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
                Spacer()
            }
            .padding(24)
            .navigationTitle("Emergency guidance")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
