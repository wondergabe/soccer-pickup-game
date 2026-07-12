//
//  RateHostSheet.swift
//  Game Finded
//
//  A simple 1–5 star rating for the host of a game you played.
//

import SwiftUI

struct RateHostSheet: View {
    let hostName: String
    let onSubmit: (_ stars: Int) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stars = 5
    @State private var isSaving = false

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
                            await onSubmit(stars)
                            Haptics.success()
                            isSaving = false
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}
