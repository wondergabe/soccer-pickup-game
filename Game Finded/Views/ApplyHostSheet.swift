//
//  ApplyHostSheet.swift
//  Game Finded
//
//  A player's request to become a host — a short pitch, sent to admins for review.
//

import SwiftUI

struct ApplyHostSheet: View {
    var onSubmitted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let service = ProfileService()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Hosts organize pickup games on field slots that facilities publish. Tell us a bit about your experience and why you'd make a great host.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Section("Your pitch") {
                    TextField("e.g. I've run weekly 6v6 games for 2 years…", text: $message, axis: .vertical)
                        .lineLimit(4...8)
                }
            }
            .navigationTitle("Apply to Host")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            do {
                                try await service.applyToHost(message: message.trimmingCharacters(in: .whitespacesAndNewlines))
                                Haptics.success()
                                onSubmitted()
                                dismiss()
                            } catch {
                                errorMessage = "Couldn't submit your application. You may already have one pending."
                                Haptics.warning()
                            }
                        }
                    }
                    .disabled(isSaving || message.trimmingCharacters(in: .whitespaces).count < 10)
                }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
}
