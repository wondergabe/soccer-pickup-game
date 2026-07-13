//
//  RateHostSheet.swift
//  Game Finded
//
//  A simple 1–5 star rating for the host of a game you played.
//

import SwiftUI

struct RateHostSheet: View {
    let hostName: String
    /// Returns true on success; false surfaces an error in the sheet.
    let onSubmit: (_ stars: Int) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var stars = 5
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Text("How was \(hostName) as a host?")
                    .font(.headline)
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { value in
                        Image(systemName: value <= stars ? "star.fill" : "star")
                            .font(.largeTitle)
                            .foregroundStyle(.yellow)
                            .onTapGesture { stars = value }
                    }
                }
                .sensoryFeedback(.selection, trigger: stars)

                Spacer()
            }
            .padding()
            .navigationTitle("Rate Host")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        Task {
                            isSaving = true
                            let ok = await onSubmit(stars)
                            isSaving = false
                            if ok {
                                Haptics.success()
                                dismiss()
                            } else {
                                errorMessage = "Couldn't submit your rating. Please try again."
                                Haptics.warning()
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }
}
