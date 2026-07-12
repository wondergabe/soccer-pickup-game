//
//  HostSlotPickerSheet.swift
//  Game Finded
//
//  Shown to approved hosts from the Games tab's ＋ button: pick an open field slot,
//  then fill in the match settings to create the game.
//

import SwiftUI

struct HostSlotPickerSheet: View {
    let slots: [Slot]
    /// Performs the host action. The sheet dismisses itself afterward.
    let onHost: (_ slot: Slot, _ skill: String, _ gender: String, _ cap: Int, _ minPlayers: Int, _ description: String?) async -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if slots.isEmpty {
                    ContentUnavailableView(
                        "No Open Slots",
                        systemImage: "calendar.badge.exclamationmark",
                        description: Text("There are no unclaimed field slots to host right now.")
                    )
                } else {
                    List(slots) { slot in
                        NavigationLink {
                            HostGameForm(slot: slot) { skill, gender, cap, minPlayers, description in
                                await onHost(slot, skill, gender, cap, minPlayers, description)
                                dismiss()
                            }
                        } label: {
                            SlotPickerRow(slot: slot)
                        }
                    }
                }
            }
            .navigationTitle("Choose a Slot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct SlotPickerRow: View {
    let slot: Slot

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(slot.facility?.name ?? "Open field").font(.headline)
                Spacer()
                Text(slot.fieldSize).font(.caption.bold())
            }
            Text(slot.startTime.formatted(date: .abbreviated, time: .shortened))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
