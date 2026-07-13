//
//  AdminView.swift
//  Game Finded
//
//  Owner-only admin panel: grant/revoke host access, create facilities, and
//  assign facility managers — no SQL required.
//

import SwiftUI

struct AdminView: View {
    @State private var facilities: [Facility] = []

    // Grant host
    @State private var hostEmail = ""

    // Create facility
    @State private var facName = ""
    @State private var facCity = ""
    @State private var facAddress = ""

    // Assign manager
    @State private var managerEmail = ""
    @State private var selectedFacility: UUID?

    @State private var message: String?
    @State private var isError = false

    private let service = AdminService()

    var body: some View {
        Form {
            Section("Grant host access") {
                TextField("Player email", text: $hostEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                HStack {
                    Button("Make host") { run { try await service.setHost(email: hostEmail, isHost: true); return "\(hostEmail) is now a host." } }
                    Spacer()
                    Button("Remove", role: .destructive) { run { try await service.setHost(email: hostEmail, isHost: false); return "Removed host from \(hostEmail)." } }
                }
                .disabled(hostEmail.isEmpty)
            }

            Section("Create facility") {
                TextField("Name", text: $facName)
                TextField("City", text: $facCity)
                TextField("Address", text: $facAddress)
                Button("Create facility") {
                    run {
                        try await service.createFacility(name: facName, city: facCity, address: facAddress)
                        await loadFacilities()
                        facName = ""; facCity = ""; facAddress = ""
                        return "Facility created."
                    }
                }
                .disabled(facName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section("Assign facility manager") {
                TextField("Manager email", text: $managerEmail)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker("Facility", selection: $selectedFacility) {
                    Text("Select…").tag(UUID?.none)
                    ForEach(facilities) { f in
                        Text(f.name).tag(UUID?.some(f.id))
                    }
                }
                Button("Assign as manager") {
                    guard let facilityId = selectedFacility else { return }
                    run {
                        try await service.addManager(email: managerEmail, facilityId: facilityId)
                        return "\(managerEmail) now manages that facility."
                    }
                }
                .disabled(managerEmail.isEmpty || selectedFacility == nil)
            }

            if let message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(isError ? .red : .green)
                }
            }
        }
        .navigationTitle("Admin")
        .task { await loadFacilities() }
    }

    private func loadFacilities() async {
        facilities = (try? await service.fetchAllFacilities()) ?? []
    }

    /// Runs an admin action, showing its result (or error) as a message.
    private func run(_ action: @escaping () async throws -> String) {
        Task {
            do {
                let result = try await action()
                message = result
                isError = false
                Haptics.success()
            } catch {
                message = error.localizedDescription
                isError = true
                Haptics.warning()
            }
        }
    }
}
