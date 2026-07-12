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
    @State private var viewModel = StatsViewModel()

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Stats")
                .background(Color(.systemGroupedBackground))
                .refreshable { await viewModel.load() }
                .task { await viewModel.load() }
                .onAppear { Task { await viewModel.load() } }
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
                    tiles
                    if viewModel.decidedGames > 0 { recordCard }
                    healthTeaser
                    recentGames
                }
                .padding()
                .animation(.snappy, value: viewModel.stats)
            }
        }
    }

    // MARK: - Career tiles

    private var tiles: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(viewModel.totalGoals)", label: "Goals", systemImage: "soccerball.inverse", tint: Brand.primary)
            StatTile(value: "\(viewModel.totalAssists)", label: "Assists", systemImage: "hand.thumbsup.fill", tint: .blue)
            StatTile(value: "\(viewModel.gamesLogged)", label: "Games", systemImage: "figure.soccer", tint: .orange)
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

    // MARK: - Health teaser (wired up in the HealthKit phase)

    private var healthTeaser: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .font(.title2)
                .foregroundStyle(.pink)
            VStack(alignment: .leading, spacing: 2) {
                Text("Apple Watch & Oura").font(.subheadline.bold())
                Text("Connect Apple Health to see heart rate, calories, and sessions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card()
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
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage).font(.title3).foregroundStyle(tint)
            Text(value).font(.title.bold()).contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Brand.cornerRadius))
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
