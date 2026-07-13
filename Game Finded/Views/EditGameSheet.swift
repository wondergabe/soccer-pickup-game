//
//  EditGameSheet.swift
//  Game Finded
//
//  Lets a host edit an existing game's settings (skill, gender, cap, minimum,
//  details). Prefilled from the current match.
//

import SwiftUI

struct EditGameSheet: View {
    let match: Match
    let onSave: (_ skill: String, _ gender: String, _ cap: Int, _ minPlayers: Int, _ description: String?) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var skill: String
    @State private var gender: String
    @State private var cap: Int
    @State private var minPlayers: Int
    @State private var details: String
    @State private var isSaving = false

    init(match: Match, onSave: @escaping (String, String, Int, Int, String?) async -> Void) {
        self.match = match
        self.onSave = onSave
        _skill = State(initialValue: match.skillLevel)
        _gender = State(initialValue: match.genderMix)
        _cap = State(initialValue: match.playerCap)
        _minPlayers = State(initialValue: match.minPlayers)
        _details = State(initialValue: match.description ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Match settings") {
                    Picker("Skill level", selection: $skill) {
                        Text("All levels").tag("all")
                        Text("Beginner").tag("beginner")
                        Text("Intermediate").tag("intermediate")
                        Text("Advanced").tag("advanced")
                    }
                    Picker("Gender mix", selection: $gender) {
                        Text("Coed").tag("coed")
                        Text("Men's").tag("mens")
                        Text("Women's").tag("womens")
                    }
                    Stepper("Player cap: \(cap)", value: $cap, in: max(2, match.joinedCount)...30)
                    Stepper("Minimum to play: \(minPlayers)", value: $minPlayers, in: 0...cap)
                }

                Section("Details (optional)") {
                    TextField("Format, rules, what to bring…", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                }

                if cap < match.joinedCount {
                    Section {
                        Text("Cap can't be below the \(match.joinedCount) players already confirmed.")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Edit Game")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: skill)
            .sensoryFeedback(.selection, trigger: gender)
            .sensoryFeedback(.selection, trigger: cap)
            .sensoryFeedback(.selection, trigger: minPlayers)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
                            await onSave(skill, gender, cap, minPlayers, trimmed.isEmpty ? nil : trimmed)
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
