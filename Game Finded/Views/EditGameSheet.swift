//
//  EditGameSheet.swift
//  Game Finded
//
//  Lets a host edit non-economic game settings. Capacity and minimum attendance
//  are price-snapshot inputs, so they stay locked after publication.
//

import SwiftUI

struct EditGameSheet: View {
    let match: Match
    let onSave: (_ skill: String, _ gender: String, _ cap: Int, _ minPlayers: Int, _ description: String?) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var vibe: Vibe
    @State private var gender: String
    @State private var details: String
    @State private var isSaving = false

    init(match: Match, onSave: @escaping (String, String, Int, Int, String?) async -> Void) {
        self.match = match
        self.onSave = onSave
        _vibe = State(initialValue: match.vibe)
        _gender = State(initialValue: match.genderMix)
        _details = State(initialValue: match.description ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Match settings") {
                    Picker("Vibe", selection: $vibe) {
                        ForEach(Vibe.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Gender mix", selection: $gender) {
                        Text("Coed").tag("coed")
                        Text("Men's").tag("mens")
                        Text("Women's").tag("womens")
                    }
                    LabeledContent("Format", value: GameFormat(playerCap: match.playerCap)?.title ?? "\(match.playerCap) players")
                    LabeledContent("Minimum to play", value: "\(match.minPlayers)")
                    Text("Format and minimum are locked with the published all-in price.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Details (optional)") {
                    TextField("Format, rules, what to bring…", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                }

            }
            .navigationTitle("Edit Game")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: vibe)
            .sensoryFeedback(.selection, trigger: gender)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
                            await onSave(
                                vibe.storedSkillLevel,
                                gender,
                                match.playerCap,
                                match.minPlayers,
                                trimmed.isEmpty ? nil : trimmed
                            )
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
