//
//  StatsView.swift
//  Game Finded
//
//  The Stats tab: a player dashboard of career soccer stats (goals, assists,
//  record) and recent games. HealthKit metrics (Apple Watch / Oura) are added in
//  a later phase.
//

import SwiftUI

struct StatsView: View {
    @State private var viewModel: StatsViewModel
    @State private var health = HealthManager()

    /// Defaults to a production view model; the screenshot harness injects one seeded
    /// with mock data. Backward compatible — `StatsView()` behaves exactly as before.
    @MainActor
    init(viewModel: StatsViewModel? = nil) {
        _viewModel = State(initialValue: viewModel ?? StatsViewModel())
    }

    // Badge celebration: seed on first load (no confetti for already-earned badges),
    // then celebrate only badges that newly appear this session.
    @State private var seenBadgeIDs: Set<String> = []
    @State private var didSeedBadges = false
    @State private var showConfetti = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Stats")
                .background(Brand.background)
                .refreshable {
                    await viewModel.load()
                    await health.restoreConnection()
                    await health.refresh()
                }
                .onAppear {
                    Task {
                        await viewModel.load()
                        await health.restoreConnection()
                        await health.refresh()
                    }
                }
                .onChange(of: viewModel.badges) { _, badges in
                    let ids = Set(badges.map(\.id))
                    guard didSeedBadges else {
                        seenBadgeIDs = ids
                        didSeedBadges = true
                        return
                    }
                    let fresh = ids.subtracting(seenBadgeIDs)
                    seenBadgeIDs = ids
                    if !fresh.isEmpty {
                        showConfetti = true
                        HapticEngine.shared.playCelebration()
                    }
                }
                .overlay {
                    if showConfetti {
                        ConfettiView { showConfetti = false }
                            .ignoresSafeArea()
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()

        case .error(let message):
            ContentUnavailableView {
                Label("Couldn't load stats", systemImage: "chart.bar.xaxis")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await viewModel.load() } }
            }

        case .loaded:
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sectionHeader("This Week")
                    recapCard
                    weekTiles
                    healthSection

                    if !viewModel.badges.isEmpty {
                        sectionHeader("Badges")
                        badgesRow
                    }

                    sectionHeader("All Time")
                    tiles
                    if viewModel.decidedGames > 0 { recordCard }

                    recentGames
                }
                .padding()
                .brandAnimation(Motion.snappy, value: viewModel.stats)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Tiles

    private var weekTiles: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(viewModel.weekGoals)", label: "Goals", tint: Brand.primary)
            StatTile(value: "\(viewModel.weekAssists)", label: "Assists", tint: Color(red: 0.18, green: 0.49, blue: 0.96))
            StatTile(value: "\(viewModel.weekGames)", label: "Games", tint: Color(red: 1.0, green: 0.478, blue: 0.239))
        }
    }

    // MARK: - Weekly recap + badges

    private var recapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recap").font(.headline)
                Spacer()
                if viewModel.streak > 0 {
                    Label("\(viewModel.streak) wk streak", systemImage: "flame.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(.orange)
                        .contentTransition(.numericText())
                }
            }
            HStack(spacing: 0) {
                recapStat("\(viewModel.weekGames)", "Games")
                recapStat("\(viewModel.weekGoals)", "Goals")
                recapStat("\(viewModel.weekAssists)", "Assists")
                recapStat("\(viewModel.weekWins)-\(viewModel.weekDraws)-\(viewModel.weekLosses)", "W-D-L")
            }
        }
        .card()
    }

    private func recapStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.title3.bold())
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var badgesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.badges) { badge in
                    TagChip(text: badge.title,
                            systemImage: badge.systemImage,
                            tint: badge.isExtra ? .secondary : Brand.primary)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private var tiles: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(viewModel.totalGoals)", label: "Goals", tint: Brand.primary)
            StatTile(value: "\(viewModel.totalAssists)", label: "Assists", tint: Color(red: 0.18, green: 0.49, blue: 0.96))
            StatTile(value: "\(viewModel.gamesLogged)", label: "Games", tint: Color(red: 1.0, green: 0.478, blue: 0.239))
        }
    }

    // MARK: - Record

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Record").font(.headline)
                Spacer()
                Text("\(viewModel.winRate)% win rate")
                    .font(.subheadline.bold())
                    .foregroundStyle(Brand.primary)
                    .contentTransition(.numericText())
            }

            GeometryReader { geo in
                HStack(spacing: 2) {
                    bar(count: viewModel.wins, total: viewModel.decidedGames, width: geo.size.width, color: Brand.primary)
                    bar(count: viewModel.draws, total: viewModel.decidedGames, width: geo.size.width, color: .gray)
                    bar(count: viewModel.losses, total: viewModel.decidedGames, width: geo.size.width, color: .red)
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())

            HStack {
                legend("\(viewModel.wins)W", color: Brand.primary)
                legend("\(viewModel.draws)D", color: .gray)
                legend("\(viewModel.losses)L", color: .red)
                Spacer()
                if let avg = viewModel.averageRating {
                    Label(String(format: "%.1f avg", avg), systemImage: "star.fill")
                        .font(.caption).foregroundStyle(.yellow)
                }
            }
        }
        .card()
    }

    private func bar(count: Int, total: Int, width: CGFloat, color: Color) -> some View {
        color.frame(width: total > 0 ? width * CGFloat(count) / CGFloat(total) : 0)
    }

    private func legend(_ text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Apple Health

    @ViewBuilder
    private var healthSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Apple Health").font(.headline)
                Spacer()
                if case .connected = health.status { syncPill }
            }

            switch health.status {
            case .unavailable:
                Text("Health data isn't available on this device.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()

            case .notConnected:
                connectCard

            case .connected:
                healthGrid
            }
        }
    }

    private var connectCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill").font(.title2).foregroundStyle(.pink)
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Apple Health").font(.subheadline.bold())
                Text("See Soccer sessions and available workout metrics.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Connect") { Task { await health.connect() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .card()
        .overlay(alignment: .bottomLeading) {
            if health.setupIssue {
                Text("Apple Health couldn’t be opened. Check Health access in Settings and try again.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
        }
    }

    private var healthGrid: some View {
        let s = health.summary
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            HealthMetricCard(value: "\(s?.soccerSessions ?? 0)", unit: "this week",
                             label: "Sessions", systemImage: "figure.soccer", tint: Brand.primary,
                             level: level(Double(s?.soccerSessions ?? 0), goal: 3),
                             status: goalStatus(Double(s?.soccerSessions ?? 0), goal: 3))
            HealthMetricCard(value: "\(s?.activeCalories ?? 0)", unit: "kcal",
                             label: "Active energy", systemImage: "flame.fill", tint: .orange,
                             level: level(Double(s?.activeCalories ?? 0), goal: 1500),
                             status: goalStatus(Double(s?.activeCalories ?? 0), goal: 1500))
            HealthMetricCard(value: distanceText, unit: "mi",
                             label: "Distance", systemImage: "figure.run", tint: .blue,
                             level: level(s?.distanceMiles ?? 0, goal: 6),
                             status: goalStatus(s?.distanceMiles ?? 0, goal: 6))
            HealthMetricCard(value: restingText, unit: "bpm",
                             label: "Resting HR", systemImage: "heart.fill", tint: .pink,
                             level: restingLevel, status: restingStatus)
            HealthMetricCard(value: "\(s?.stepsToday ?? 0)", unit: "today",
                             label: "Steps", systemImage: "shoeprints.fill", tint: .teal,
                             level: level(Double(s?.stepsToday ?? 0), goal: 10000),
                             status: goalStatus(Double(s?.stepsToday ?? 0), goal: 10000))
        }
    }

    @ViewBuilder
    private var syncPill: some View {
        if health.isRefreshing {
            Label("Syncing…", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(.secondary)
                .font(.caption.bold())
        } else if health.lastUpdated != nil {
            HStack(spacing: 6) {
                PulsingDot()
                Text("Synced now")
            }
            .font(.caption.bold())
            .foregroundStyle(Brand.primary)
        }
    }

    private var distanceText: String { String(format: "%.1f", health.summary?.distanceMiles ?? 0) }
    private var restingText: String {
        if let hr = health.summary?.restingHR { return "\(Int(hr.rounded()))" }
        return "—"
    }

    // Goal-progress helpers (fraction toward a weekly/daily target).
    private func level(_ value: Double, goal: Double) -> Double { min(max(value / goal, 0), 1) }
    private func goalStatus(_ value: Double, goal: Double) -> MetricStatus {
        let ratio = value / goal
        if ratio >= 1 { return MetricStatus(text: "Great", color: Brand.primary) }
        if ratio >= 0.5 { return MetricStatus(text: "On track", color: .orange) }
        return MetricStatus(text: "Low", color: .secondary)
    }

    // Resting HR uses standard adult ranges (lower fill = healthier).
    private var restingLevel: Double? {
        guard let hr = health.summary?.restingHR else { return nil }
        return min(max((hr - 40) / 60, 0), 1)
    }
    private var restingStatus: MetricStatus? {
        guard let hr = health.summary?.restingHR else { return nil }
        if hr < 60 { return MetricStatus(text: "Low", color: .blue) }
        if hr <= 100 { return MetricStatus(text: "Normal", color: Brand.primary) }
        return MetricStatus(text: "Elevated", color: .red)
    }

    // MARK: - Recent games

    @ViewBuilder
    private var recentGames: some View {
        if viewModel.stats.isEmpty {
            ContentUnavailableView(
                "No Stats Yet",
                systemImage: "chart.bar.doc.horizontal",
                description: Text("Open a game you played and tap “Log your stats.”")
            )
            .padding(.top, 24)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recent games").font(.headline)
                ForEach(viewModel.stats) { stat in
                    StatRow(stat: stat)
                }
            }
        }
    }
}

// MARK: - Components

private struct StatTile: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 42, weight: .heavy))
                .tracking(-1)
                .foregroundStyle(tint)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous)
                .fill(Brand.card)
                .softCardShadow()
        )
    }
}

struct MetricStatus {
    let text: String
    let color: Color
}

private struct HealthMetricCard: View {
    let value: String
    let unit: String
    let label: String
    let systemImage: String
    let tint: Color
    var level: Double?
    var status: MetricStatus?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: systemImage).foregroundStyle(tint)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value).font(.title2.bold()).contentTransition(.numericText())
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
                Text(label).font(.caption).foregroundStyle(.secondary)
                if let status {
                    Text(status.text).font(.caption2.bold()).foregroundStyle(status.color)
                }
            }
            Spacer()
            if let level {
                indicator(level: level, color: status?.color ?? tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous)
                .fill(Brand.card)
                .softCardShadow()
        )
    }

    private func indicator(level: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(color)
                    .frame(height: geo.size.height * max(0.08, min(level, 1)))
            }
        }
        .frame(width: 6)
        .padding(.vertical, 2)
    }
}

private struct StatRow: View {
    let stat: GameStat

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stat.match?.slot?.facility?.name ?? "Pickup game")
                    .font(.subheadline.weight(.semibold))
                if let start = stat.match?.slot?.startTime {
                    Text(start.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 10) {
                metric("\(stat.goals)", "soccerball.inverse")
                metric("\(stat.assists)", "hand.thumbsup")
                if let label = stat.resultLabel {
                    Text(label)
                        .font(.caption.bold())
                        .frame(width: 22, height: 22)
                        .background(resultColor.opacity(0.18), in: Circle())
                        .foregroundStyle(resultColor)
                }
            }
        }
        .card()
    }

    private func metric(_ value: String, _ symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.caption2)
            Text(value).font(.subheadline.weight(.medium))
        }
        .foregroundStyle(.secondary)
    }

    private var resultColor: Color {
        switch stat.result {
        case "win": Brand.primary
        case "loss": .red
        default: .gray
        }
    }
}
