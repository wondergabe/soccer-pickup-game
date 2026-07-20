//
//  HostGameSheet.swift
//  Game Finded
//
//  The form a host fills in after picking an open slot: skill level, gender mix,
//  and player cap. Designed to be pushed inside the host slot picker's navigation
//  stack, so it has no navigation stack of its own.
//

import SwiftUI

struct HostGameForm: View {
    let slot: Slot
    /// Called with the chosen settings; the caller performs the async host + dismiss.
    let onHost: (_ skill: String, _ gender: String, _ cap: Int, _ minPlayers: Int, _ description: String?) async -> Void

    @State private var vibe: Vibe = .allLevels
    @State private var gender = "coed"
    @State private var cap = 12
    @State private var minPlayers = 8
    @State private var details = ""
    @State private var isSubmitting = false

    var body: some View {
        Form {
            Section("Field") {
                LabeledContent("Facility", value: slot.facility?.name ?? "—")
                LabeledContent("Field size", value: slot.fieldSize)
                LabeledContent("Fee", value: slot.basePrice.formatted(.currency(code: "USD")))
            }

            Section("Match settings") {
                Picker("Vibe", selection: $vibe) {
                    ForEach(Vibe.allCases) { Text($0.title).tag($0) }
                }
                Picker("Gender mix", selection: $gender) {
                    Text("Coed").tag("coed")
                    Text("Men's").tag("mens")
                    Text("Women's").tag("womens")
                }
                Stepper("Player cap: \(cap)", value: $cap, in: 2...30)
                Stepper("Minimum to play: \(minPlayers)", value: $minPlayers, in: 0...cap)
            }

            Section("Details (optional)") {
                TextField("Format, rules, what to bring…", text: $details, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section {
                Text("You'll be added as the first player. \(cap - 1) more can join."
                     + (minPlayers > 0 ? " The game runs once \(minPlayers) confirm." : ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Host Game")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: vibe)
        .sensoryFeedback(.selection, trigger: gender)
        .sensoryFeedback(.selection, trigger: cap)
        .sensoryFeedback(.selection, trigger: minPlayers)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Host") {
                    Task {
                        isSubmitting = true
                        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        await onHost(vibe.storedSkillLevel, gender, cap, minPlayers, trimmed.isEmpty ? nil : trimmed)
                        isSubmitting = false
                    }
                }
                .disabled(isSubmitting)
            }
        }
    }
}
