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
    @State private var cap: Int
    @State private var minPlayers: Int
    @State private var details = ""
    @State private var isSubmitting = false

    init(
        slot: Slot,
        onHost: @escaping (_ skill: String, _ gender: String, _ cap: Int, _ minPlayers: Int, _ description: String?) async -> Void
    ) {
        self.slot = slot
        self.onHost = onHost
        let recommendedCap = Self.recommendedCapacity(for: slot.fieldSize)
        _cap = State(initialValue: recommendedCap)
        _minPlayers = State(initialValue: max(2, recommendedCap - 2))
    }

    var body: some View {
        Form {
            Section("Field") {
                LabeledContent("Facility", value: slot.facility?.name ?? "—")
                LabeledContent("Field", value: slot.fieldSize)
                LabeledContent("Duration", value: "\(durationMinutes) minutes")
                LabeledContent("Player price", value: "Calculated automatically")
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
                Stepper("Minimum to play: \(minPlayers)", value: $minPlayers, in: 2...cap)
            }

            Section("Details (optional)") {
                TextField("Format, rules, what to bring…", text: $details, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section {
                Text("Your host spot is complimentary and counts toward the "
                     + "\(minPlayers)-player minimum. "
                     + "\(max(0, minPlayers - 1)) paid players are required.")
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
        .onChange(of: cap) { _, newCap in
            minPlayers = min(minPlayers, newCap)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Host") {
                    Task {
                        isSubmitting = true
                        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        await onHost(
                            vibe.storedSkillLevel,
                            gender,
                            cap,
                            minPlayers,
                            trimmed.isEmpty ? nil : trimmed
                        )
                        isSubmitting = false
                    }
                }
                .disabled(isSubmitting)
            }
        }
    }

    private var durationMinutes: Int {
        Int(slot.endTime.timeIntervalSince(slot.startTime) / 60)
    }

    private static func recommendedCapacity(for fieldSize: String) -> Int {
        guard let teamSize = Int(fieldSize.split(separator: "v").first ?? "") else {
            return 12
        }
        return min(max(teamSize * 2, 2), 30)
    }
}
