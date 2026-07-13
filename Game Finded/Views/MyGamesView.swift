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

    /// Games the user is hosting, confirmed in, or waitlisted for.
    private var mine: [Match] {
        viewModel.matches.filter {
            $0.isHosted(by: viewModel.currentUserId) || $0.isJoined(by: viewModel.currentUserId)
        }
    }

    private var upcoming: [Match] {
        mine.filter { ($0.slot?.endTime ?? .distantFuture) > Date() }
            .sorted { ($0.slot?.startTime ?? .distantFuture) < ($1.slot?.startTime ?? .distantFuture) }
    }

    private var past: [Match] {
        mine.filter { ($0.slot?.endTime ?? .distantFuture) <= Date() }
            .sorted { ($0.slot?.startTime ?? .distantPast) > ($1.slot?.startTime ?? .distantPast) }
    }

    /// A finished game the user still needs to log stats and/or rate the host for.
    private func needsInput(_ match: Match) -> Bool {
        let uid = viewModel.currentUserId
        guard match.isHosted(by: uid) || match.isConfirmed(by: uid) else { return false }
        let notLogged = !viewModel.loggedMatchIds.contains(match.id)
        let notRated = !match.isHosted(by: uid) && !viewModel.ratedMatchIds.contains(match.id)
        return notLogged || notRated
    }

    var body: some View {
        NavigationStack {
            Group {
                if mine.isEmpty {
                    ContentUnavailableView(
                        "Nothing Booked Yet",
                        systemImage: "calendar",
                        description: Text("Games you host or join will show up here. Head to the Games tab to find one.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14, pinnedViews: [.sectionHeaders]) {
                            section("Upcoming", matches: upcoming)
                            section("Past", matches: past)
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
                ForEach(matches) { match in
                    NavigationLink {
                        MatchDetailView(matchId: match.id, viewModel: viewModel)
                    } label: {
                        MatchCard(
                            match: match,
                            currentUserId: viewModel.currentUserId,
                            players: viewModel.players
                        )
                        .opacity(title == "Past" ? 0.75 : 1)
                        .overlay(alignment: .topTrailing) {
                            if title == "Past" && needsInput(match) {
                                Text("Needs input")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(.orange, in: Capsule())
                                    .foregroundStyle(.white)
                                    .padding(10)
                            }
                        }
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
}
