//
//  StatsLogSheet.swift
//  Game Finded
//
//  Log (or edit) your stat line for a game: goals, assists, result, self-rating,
//  and clean sheet. Prefills any existing entry.
//

import SwiftUI

struct StatsLogSheet: View {
    let matchId: UUID
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss

    @State private var goals = 0
    @State private var assists = 0
    @State private var result: String?
    @State private var rating = 0        // 0 = not rated
    @State private var cleanSheet = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let service = StatsService()

    var body: some View {
        NavigationStack {
            Form {
                Section("Scoring") {
                    Stepper("Goals: \(goals)", value: $goals, in: 0...50)
                    Stepper("Assists: \(assists)", value: $assists, in: 0...50)
                }

                Section("Result") {
                    Picker("Result", selection: $result) {
                        Text("—").tag(String?.none)
                        Text("Win").tag(String?("win"))
                        Text("Draw").tag(String?("draw"))
                        Text("Loss").tag(String?("loss"))
                    }
                    .pickerStyle(.segmented)
                }

                Section("Performance") {
                    Stepper(rating == 0 ? "Self rating: —" : "Self rating: \(rating)/10",
                            value: $rating, in: 0...10)
                    Toggle("Clean sheet", isOn: $cleanSheet)
                }
            }
            .navigationTitle("Log Stats")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: goals)
            .sensoryFeedback(.selection, trigger: assists)
            .sensoryFeedback(.selection, trigger: result)
            .sensoryFeedback(.selection, trigger: rating)
            .sensoryFeedback(.selection, trigger: cleanSheet)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving)
                }
            }
            .task { await loadExisting() }
            .alert("Couldn't save", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func loadExisting() async {
        if let existing = try? await service.fetchStat(matchId: matchId) {
            goals = existing.goals
            assists = existing.assists
            result = existing.result
            rating = existing.selfRating ?? 0
            cleanSheet = existing.cleanSheet
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.save(
                matchId: matchId,
                goals: goals,
                assists: assists,
                result: result,
                selfRating: rating == 0 ? nil : rating,
                cleanSheet: cleanSheet
            )
            Haptics.success()
            // Dismiss first: `onSaved` mutates presenter state (and may queue a
            // follow-up sheet), and doing that in the same transaction as the
            // dismissal can swallow it and leave this sheet stuck on screen.
            dismiss()
            onSaved()
        } catch {
            errorMessage = "We couldn't save your stats. Please try again."
            Haptics.warning()
        }
    }
}
