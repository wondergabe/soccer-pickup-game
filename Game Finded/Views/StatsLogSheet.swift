//
//  StatsLogSheet.swift
//  Game Finded
//
//  Combined post-game recap: private Apple Health Soccer metrics plus the manual
//  scoring line that is saved to Supabase.
//

import SwiftUI

struct StatsLogSheet: View {
    var onSaved: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: StatsLogViewModel

    @MainActor
    init(match: Match, onSaved: @escaping () -> Void = {}) {
        self.onSaved = onSaved
        _viewModel = State(initialValue: StatsLogViewModel(match: match))
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        NavigationStack {
            Form {
                appleHealthSection

                Section("Scoring") {
                    Stepper("Goals: \(viewModel.goals)", value: $viewModel.goals, in: 0...50)
                    Stepper("Assists: \(viewModel.assists)", value: $viewModel.assists, in: 0...50)
                }

                Section("Result") {
                    Picker("Result", selection: $viewModel.result) {
                        Text("—").tag(String?.none)
                        Text("Win").tag(String?("win"))
                        Text("Draw").tag(String?("draw"))
                        Text("Loss").tag(String?("loss"))
                    }
                    .pickerStyle(.segmented)
                }

                Section("Performance") {
                    Stepper(
                        viewModel.rating == 0 ? "Self rating: —" : "Self rating: \(viewModel.rating)/10",
                        value: $viewModel.rating,
                        in: 0...10
                    )
                    Toggle("Clean sheet", isOn: $viewModel.cleanSheet)
                }
            }
            .navigationTitle("Game Recap")
            .navigationBarTitleDisplayMode(.inline)
            .sensoryFeedback(.selection, trigger: viewModel.goals)
            .sensoryFeedback(.selection, trigger: viewModel.assists)
            .sensoryFeedback(.selection, trigger: viewModel.result)
            .sensoryFeedback(.selection, trigger: viewModel.rating)
            .sensoryFeedback(.selection, trigger: viewModel.cleanSheet)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(viewModel.isSaving)
                }
            }
            .task { await viewModel.load() }
            .alert(
                "Couldn't save",
                isPresented: Binding(
                    get: { viewModel.saveError != nil },
                    set: { if !$0 { viewModel.clearSaveError() } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(viewModel.saveError ?? "")
            }
        }
    }

    // MARK: - Apple Health

    @ViewBuilder
    private var appleHealthSection: some View {
        Section {
            switch viewModel.healthState {
            case .unavailable:
                healthMessage(
                    title: "Apple Health unavailable",
                    message: "You can still save your game stats.",
                    systemImage: "heart.slash"
                )

            case .notConnected:
                healthMessage(
                    title: "Add your workout",
                    message: "Connect Apple Health to import a Soccer workout. Health metrics stay on this device.",
                    systemImage: "heart.fill"
                )
                Button("Connect Apple Health") {
                    Task { await viewModel.connectHealth() }
                }

            case .loading:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Checking Apple Health…")
                        .foregroundStyle(.secondary)
                }

            case .noWorkout:
                healthMessage(
                    title: "No Soccer workout yet",
                    message: "Your wearable may still be syncing. Make sure the workout was saved as Soccer, then check again.",
                    systemImage: "applewatch.slash"
                )
                retryButton

            case .matched(let metrics):
                sessionSummary(metrics)
                retryButton

            case .ambiguous(let workouts):
                healthMessage(
                    title: "Choose your workout",
                    message: "More than one Soccer workout overlaps this game.",
                    systemImage: "list.bullet"
                )
                ForEach(workouts) { workout in
                    Button {
                        Task { await viewModel.selectWorkout(workout) }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(workout.startDate.formatted(date: .omitted, time: .shortened))
                                .font(.subheadline.weight(.semibold))
                            Text("\(durationText(workout.duration)) · \(workout.sourceName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                retryButton

            case .error(let message):
                healthMessage(
                    title: "Apple Health needs another moment",
                    message: message,
                    systemImage: "arrow.triangle.2.circlepath"
                )
                retryButton
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Workout metrics are read from Apple Health and never uploaded to kickr.")
        }
    }

    private var retryButton: some View {
        Button {
            Task { await viewModel.refreshHealth() }
        } label: {
            Label("Check Apple Health again", systemImage: "arrow.clockwise")
        }
    }

    private func healthMessage(title: String, message: String, systemImage: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Brand.primary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func sessionSummary(_ metrics: HealthSessionMetrics) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Soccer workout found", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.primary)
                    Text("\(metrics.sourceName) · \(metrics.startDate.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                healthMetric(durationText(metrics.duration), "Time", "clock.fill")
                healthMetric(optionalInteger(metrics.steps), "Steps", "shoeprints.fill")
                healthMetric(optionalDistance(metrics.distanceMiles), "Miles", "figure.run")
                healthMetric(optionalInteger(metrics.activeCalories.map { Int($0.rounded()) }), "Active cal", "flame.fill")
                healthMetric(optionalHeartRate(metrics.averageHeartRate), "Avg HR", "heart.fill")
                healthMetric(optionalHeartRate(metrics.maximumHeartRate), "Max HR", "heart.circle.fill")
            }
        }
        .padding(.vertical, 4)
    }

    private func healthMetric(_ value: String, _ label: String, _ systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(Brand.primary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.subheadline.weight(.semibold))
                Text(label).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func durationText(_ duration: TimeInterval) -> String {
        let minutes = max(0, Int((duration / 60).rounded()))
        let hours = minutes / 60
        let remainder = minutes % 60
        return hours > 0 ? "\(hours)h \(remainder)m" : "\(minutes)m"
    }

    private func optionalInteger(_ value: Int?) -> String {
        value?.formatted() ?? "—"
    }

    private func optionalDistance(_ miles: Double?) -> String {
        miles.map { String(format: "%.2f", $0) } ?? "—"
    }

    private func optionalHeartRate(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded())) bpm" } ?? "—"
    }

    // MARK: - Save

    private func save() async {
        guard await viewModel.save() else { return }
        // Dismiss first: `onSaved` mutates presenter state (and may queue a
        // follow-up sheet), which can otherwise wedge two sheet presentations.
        dismiss()
        onSaved()
    }
}
