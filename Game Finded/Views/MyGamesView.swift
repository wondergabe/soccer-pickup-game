//
//  MyGamesView.swift
//  Game Finded
//
//  The My Games tab: the games you're hosting, playing (confirmed), or waiting on.
//  Reads from the shared GamesViewModel so it stays in sync with the Games tab and
//  Realtime, and taps open the same detail screen.
//

import SwiftUI

struct MyGamesView: View {
    let viewModel: GamesViewModel

    private var hosting: [Match] {
        viewModel.matches.filter { $0.isHosted(by: viewModel.currentUserId) }
    }
    private var playing: [Match] {
        viewModel.matches.filter {
            !$0.isHosted(by: viewModel.currentUserId) && $0.isConfirmed(by: viewModel.currentUserId)
        }
    }
    private var waitlisted: [Match] {
        viewModel.matches.filter { $0.isWaitlisted(by: viewModel.currentUserId) }
    }

    private var isEmpty: Bool {
        hosting.isEmpty && playing.isEmpty && waitlisted.isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if isEmpty {
                    ContentUnavailableView(
                        "Nothing Booked Yet",
                        systemImage: "calendar",
                        description: Text("Games you host or join will show up here. Head to the Games tab to find one.")
                    )
                } else {
                    List {
                        section("Hosting", matches: hosting)
                        section("Playing", matches: playing)
                        section("Waitlist", matches: waitlisted)
                    }
                }
            }
            .navigationTitle("My Games")
            .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, matches: [Match]) -> some View {
        if !matches.isEmpty {
            Section(title) {
                ForEach(sortedByStart(matches)) { match in
                    NavigationLink {
                        MatchDetailView(matchId: match.id, viewModel: viewModel)
                    } label: {
                        MyGameRow(match: match, currentUserId: viewModel.currentUserId)
                    }
                }
            }
        }
    }

    private func sortedByStart(_ matches: [Match]) -> [Match] {
        matches.sorted {
            ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture)
        }
    }
}

// MARK: - Row

private struct MyGameRow: View {
    let match: Match
    let currentUserId: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(match.slot?.facility?.name ?? "Pickup game")
                    .font(.headline)
                Spacer()
                if let start = match.slot?.startTime {
                    Text(start.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                if let size = match.slot?.fieldSize {
                    Text("Indoor · \(size)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(match.joinedCount)/\(match.playerCap)")
                    .font(.subheadline).fontWeight(.semibold)
                    .foregroundStyle(match.isFull ? .red : .primary)
            }
        }
        .padding(.vertical, 4)
    }
}
