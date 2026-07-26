//
//  HealthTrackingPrimerSheet.swift
//  Game Finded
//
//  Lightweight game-day instructions for recording a Soccer workout that can be
//  imported through Apple Health after the game.
//

import SwiftUI

struct HealthTrackingPrimerSheet: View {
    let kickoff: Date

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "figure.soccer")
                        .font(.system(size: 44))
                        .foregroundStyle(Brand.primary)
                    Text("Track this game")
                        .font(.largeTitle.bold())
                    Text("Kickoff is \(kickoff.formatted(date: .omitted, time: .shortened)). Record the session as Soccer so kickr can find it afterward.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                instruction(
                    number: 1,
                    title: "Open your workout app",
                    detail: "Use Apple Watch or another wearable connected to Apple Health."
                )
                instruction(
                    number: 2,
                    title: "Choose Soccer",
                    detail: "If your wearable detects the activity automatically, confirm its type as Soccer."
                )
                instruction(
                    number: 3,
                    title: "Save when the game ends",
                    detail: "kickr will privately import time, steps, miles, calories, and available heart-rate metrics."
                )

                Spacer()

                VStack(spacing: 10) {
                    Button("Got it") {
                        Haptics.tap()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)

                    Label("Your Apple Health metrics stay on this device.", systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(24)
            .background(Brand.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func instruction(number: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Brand.primary, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
