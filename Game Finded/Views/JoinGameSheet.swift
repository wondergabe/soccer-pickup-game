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
    /// Performs the RSVP with the chosen position + note, plus whether to remember
    /// the position as the player's default. Sheet dismisses after.
    let onConfirm: (_ position: String, _ note: String?, _ remember: Bool) async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var position = "cm"
    @State private var note = ""
    @State private var agreed = false
    @State private var remember = true
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let slot = match.slot {
                        LabeledContent("Where", value: slot.facility?.name ?? "—")
                        LabeledContent("When", value: slot.startTime.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("Format", value: "\(slot.fieldSize) · \(genderLabel)")
                        LabeledContent("Cost", value: match.isPaid ? feeText : "Free")
                    }
                } header: {
                    Text("Game")
                } footer: {
                    if match.isPaid {
                        Text("Paid securely with Apple Pay.")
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

                    Toggle("Remember my position", isOn: $remember)
                        .font(.subheadline)
                } header: {
                    Text("Your position")
                } footer: {
                    Text("ST striker · CM midfield · CB defense · GK keeper"
                         + (remember ? "\nWe'll prefill this so joining is one tap next time." : ""))
                }

                Section("Note to host (optional)") {
                    TextField("First-timer, might be 5 min late…", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let slot = match.slot {
                    Section {
                        RefundTimelineView(policy: RefundPolicy(kickoff: slot.startTime), now: Date())
                            .padding(.vertical, 4)
                    } header: {
                        Text("Cancellation policy")
                    } footer: {
                        Text("Cancel early for the most credit — windows are based on kickoff time.")
                    }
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
            .sensoryFeedback(.selection, trigger: remember)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle) {
                        Task {
                            isSubmitting = true
                            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                            await onConfirm(position, trimmed.isEmpty ? nil : trimmed, remember)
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

    private var feeText: String {
        match.perHeadFee.formatted(.currency(code: "USD"))
    }

    /// Confirm CTA reflects free vs. paid and the waitlist state.
    private var confirmTitle: String {
        switch (match.isPaid, isWaitlist) {
        case (true, true):  "Pay \(feeText) & Join Waitlist"
        case (true, false): "Pay \(feeText) & Join"
        case (false, true): "Join Waitlist"
        case (false, false): "Confirm"
        }
    }
}

// MARK: - Refund timeline

/// A visual full → 50% → none refund timeline, with the tier that applies right
/// now highlighted. Display-only: it sets expectations up front, where ambiguous
/// cancellation terms would otherwise generate support tickets.
private struct RefundTimelineView: View {
    let policy: RefundPolicy
    let now: Date

    private var currentTier: RefundPolicy.Tier { policy.current(now: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(Array(RefundPolicy.orderedTiers.enumerated()), id: \.offset) { _, tier in
                    Capsule()
                        .fill(Self.color(tier).opacity(tier == currentTier ? 1 : 0.22))
                        .frame(height: 6)
                }
            }

            VStack(spacing: 10) {
                tierRow(.full, window: "Until \(dateText(policy.fullUntil))")
                tierRow(.half, window: "\(dateText(policy.fullUntil)) – \(dateText(policy.halfUntil))")
                tierRow(.none, window: "After \(dateText(policy.halfUntil))")
            }
        }
    }

    private func tierRow(_ tier: RefundPolicy.Tier, window: String) -> some View {
        let active = tier == currentTier
        return HStack(spacing: 10) {
            Circle().fill(Self.color(tier)).frame(width: 10, height: 10)
            Text(tier.label).font(.subheadline.weight(active ? .semibold : .regular))
            Spacer()
            Text(window).font(.caption).foregroundStyle(.secondary)
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Self.color(tier))
                .opacity(active ? 1 : 0)
        }
        .opacity(active ? 1 : 0.6)
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private static func color(_ tier: RefundPolicy.Tier) -> Color {
        switch tier {
        case .full: .green
        case .half: .orange
        case .none: .red
        }
    }
}
