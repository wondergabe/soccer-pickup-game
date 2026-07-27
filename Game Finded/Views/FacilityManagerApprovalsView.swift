//
//  FacilityManagerApprovalsView.swift
//  Game Finded
//
//  Direct owner workflow for granting a registered account access to one
//  facility. The server validates and audits every approval.
//

import SwiftUI

struct FacilityManagerApprovalsView: View {
    @State private var viewModel: FacilityManagerApprovalsViewModel

    init(facilities: [Facility]) {
        _viewModel = State(
            initialValue: FacilityManagerApprovalsViewModel(facilities: facilities)
        )
    }

    var body: some View {
        Form {
            approvalSection
            assignmentsSection
        }
        .navigationTitle("Facility Managers")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .alert(
            "Approval failed",
            isPresented: Binding(
                get: { viewModel.actionError != nil },
                set: { if !$0 { viewModel.actionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.actionError ?? "")
        }
        .alert(
            "Approved",
            isPresented: Binding(
                get: { viewModel.successMessage != nil },
                set: { if !$0 { viewModel.successMessage = nil } }
            )
        ) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(viewModel.successMessage ?? "")
        }
    }

    private var approvalSection: some View {
        Section {
            TextField("Registered account email", text: $viewModel.email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if viewModel.facilities.isEmpty {
                Text("Create a facility before assigning its manager.")
                    .foregroundStyle(.secondary)
            } else {
                Picker("Facility", selection: $viewModel.selectedFacilityId) {
                    ForEach(viewModel.facilities) { facility in
                        Text(facility.name).tag(UUID?.some(facility.id))
                    }
                }
            }

            Button {
                Task { await viewModel.approve() }
            } label: {
                HStack {
                    if viewModel.isApproving { ProgressView() }
                    Text("Approve Manager")
                        .fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "checkmark.shield.fill")
                }
                .frame(minHeight: 44)
            }
            .disabled(!viewModel.canApprove)
        } header: {
            Text("Approve")
        } footer: {
            Text("The account must already be registered. Approval grants manager access only to the selected facility and is recorded in Supabase.")
        }
    }

    @ViewBuilder
    private var assignmentsSection: some View {
        Section("Approved Managers") {
            switch viewModel.state {
            case .loading:
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            case .error(let message):
                VStack(alignment: .leading, spacing: 10) {
                    Text(message).foregroundStyle(.secondary)
                    Button("Retry") { Task { await viewModel.load() } }
                }
            case .loaded:
                if viewModel.assignments.isEmpty {
                    Text("No facility managers are currently approved.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.assignments) { assignment in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(assignment.personLabel)
                                .font(.body.weight(.semibold))
                            if assignment.personLabel != assignment.email {
                                Text(assignment.email)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("\(assignment.facilityName) · \(assignment.role.capitalized)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
