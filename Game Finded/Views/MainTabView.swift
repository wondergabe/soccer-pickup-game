//
//  MainTabView.swift
//  Game Finded
//
//  The signed-in shell: three tabs. Games and My Games are placeholders for now
//  (Steps 2–3); Profile has a working Sign Out button.
//

import SwiftUI

struct MainTabView: View {
    // One shared games view-model across tabs, so Games and My Games stay in
    // sync (same data, same Realtime subscription, same detail screen).
    @State private var gamesViewModel = GamesViewModel()
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            GamesView(viewModel: gamesViewModel)
                .tag(0)
                .tabItem { Label("Games", systemImage: "sportscourt") }

            MyGamesView(viewModel: gamesViewModel)
                .tag(1)
                .tabItem { Label("My Games", systemImage: "calendar") }

            StatsView()
                .tag(2)
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }

            ProfileView()
                .tag(3)
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
        .tint(Brand.primary)
        .sensoryFeedback(.selection, trigger: selection)
        .task {
            await gamesViewModel.load()
            gamesViewModel.startRealtime()
        }
    }
}

// MARK: - Profile

private struct ProfileView: View {
    @Environment(AuthViewModel.self) private var auth

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(role: .destructive) {
                        Task { await auth.signOut() }
                    } label: {
                        Text("Sign Out")
                    }
                }
            }
            .navigationTitle("Profile")
        }
    }
}
