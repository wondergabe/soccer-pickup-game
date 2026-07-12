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
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                            section("Hosting", matches: hosting)
                            section("Playing", matches: playing)
                            section("Waitlist", matches: waitlisted)
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                    }
                    .background(Color(.systemGroupedBackground))
                }
            }
            .navigationTitle("My Games")
            .refreshable { await viewModel.load() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, matches: [Match]) -> some View {
        if !matches.isEmpty {
            Section {
                ForEach(sortedByStart(matches)) { match in
                    NavigationLink {
                        MatchDetailView(matchId: match.id, viewModel: viewModel)
                    } label: {
                        MatchCard(
                            match: match,
                            currentUserId: viewModel.currentUserId,
                            players: viewModel.players
                        )
                    }
                    .buttonStyle(PressableCardStyle())
                }
            } header: {
                Text(title)
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .background(Color(.systemGroupedBackground))
            }
        }
    }

    private func sortedByStart(_ matches: [Match]) -> [Match] {
        matches.sorted {
            ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture)
        }
    }
}
