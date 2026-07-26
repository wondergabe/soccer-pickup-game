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
    @State private var details = ""
    @State private var isSubmitting = false

    var body: some View {
        Form {
            Section("Field") {
                LabeledContent("Facility", value: slot.facility?.name ?? "—")
                LabeledContent("Field", value: slot.fieldSize)
                LabeledContent("Duration", value: "\(durationMinutes) minutes")
                LabeledContent("Player price", value: "Server-approved all-in total")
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
                LabeledContent("Format", value: launchFormat?.title ?? "Unsupported")
            }

            Section("Details (optional)") {
                TextField("Format, rules, what to bring…", text: $details, axis: .vertical)
                    .lineLimit(3...6)
            }

            Section {
                if let format = launchFormat {
                    Text("Your host spot is complimentary and counts toward the "
                         + "\(format.minimumAttendance)-player minimum. "
                         + "\(format.minimumPaidPlayers) paid players are required.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("This slot cannot publish: launch inventory must be configured as 7v7 or 8v8.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if durationMinutes != 60 {
                    Text("This slot cannot publish: launch games must be exactly 60 minutes.")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Host Game")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: vibe)
        .sensoryFeedback(.selection, trigger: gender)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Host") {
                    Task {
                        guard let format = launchFormat else { return }
                        isSubmitting = true
                        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        await onHost(
                            vibe.storedSkillLevel,
                            gender,
                            format.capacity,
                            format.minimumAttendance,
                            trimmed.isEmpty ? nil : trimmed
                        )
                        isSubmitting = false
                    }
                }
                .disabled(isSubmitting || durationMinutes != 60 || launchFormat == nil)
            }
        }
    }

    private var launchFormat: GameFormat? {
        GameFormat(rawValue: slot.fieldSize)
    }

    private var durationMinutes: Int {
        Int(slot.endTime.timeIntervalSince(slot.startTime) / 60)
    }
}
