//
//  JoinGameSheet.swift
//  Game Finded
//
//  The sign-up step shown when a player taps Join: a summary, a position
//  preference, an optional note to the host, and a "show up + agree to rules"
//  confirmation before the spot is reserved.
//

import SwiftUI

struct JoinGameSheet: View {
    let match: Match
    let isWaitlist: Bool
    /// Performs the RSVP with the chosen position + note. Sheet dismisses after.
    let onConfirm: (_ position: String, _ note: String?) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var position = "cm"
    @State private var note = ""
    @State private var agreed = false
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Game") {
                    if let slot = match.slot {
                        LabeledContent("Where", value: slot.facility?.name ?? "—")
                        LabeledContent("When", value: slot.startTime.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("Format", value: "\(slot.fieldSize) · \(genderLabel)")
                        LabeledContent("Field fee", value: slot.basePrice.formatted(.currency(code: "USD")))
                    }
                }

                Section {
                    Picker("Position", selection: $position) {
                        Text("ST").tag("st")
                        Text("CM").tag("cm")
                        Text("CB").tag("cb")
                        Text("GK").tag("gk")
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Your position")
                } footer: {
                    Text("ST striker · CM midfield · CB defense · GK keeper")
                }

                Section("Note to host (optional)") {
                    TextField("First-timer, might be 5 min late…", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }

                Section {
                    Toggle(isOn: $agreed) {
                        Text("I'll show up on time and follow the house rules.")
                            .font(.footnote)
                    }
                } footer: {
                    if isWaitlist {
                        Text("This game is full — you'll join the waitlist and be moved in automatically if a spot opens.")
                    }
                }
            }
            .navigationTitle(isWaitlist ? "Join Waitlist" : "Join Game")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: position)
            .sensoryFeedback(.selection, trigger: agreed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isWaitlist ? "Join Waitlist" : "Confirm") {
                        Task {
                            isSubmitting = true
                            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                            await onConfirm(position, trimmed.isEmpty ? nil : trimmed)
                            isSubmitting = false
                            dismiss()
                        }
                    }
                    .disabled(!agreed || isSubmitting)
                }
            }
        }
    }

    private var genderLabel: String {
        switch match.genderMix {
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Co-ed"
        }
    }
}
