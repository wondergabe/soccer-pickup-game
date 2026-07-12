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
    let onHost: (_ skill: String, _ gender: String, _ cap: Int) async -> Void

    @State private var skill = "all"
    @State private var gender = "coed"
    @State private var cap = 12
    @State private var isSubmitting = false

    var body: some View {
        Form {
            Section("Field") {
                LabeledContent("Facility", value: slot.facility?.name ?? "—")
                LabeledContent("Field size", value: slot.fieldSize)
                LabeledContent("Fee", value: slot.basePrice.formatted(.currency(code: "USD")))
            }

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
                Stepper("Player cap: \(cap)", value: $cap, in: 2...30)
            }

            Section {
                Text("You'll be added as the first player. \(cap - 1) more can join.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Host Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Host") {
                    Task {
                        isSubmitting = true
                        await onHost(skill, gender, cap)
                        isSubmitting = false
                    }
                }
                .disabled(isSubmitting)
            }
        }
    }
}
