//
//  MainTabView.swift
//  Game Finded
//
//  The signed-in shell: three tabs. Games and My Games are placeholders for now
//  (Steps 2–3); Profile has a working Sign Out button.
//

import SwiftUI

struct MainTabView: View {
    var body: some View {
        TabView {
            GamesPlaceholderView()
                .tabItem { Label("Games", systemImage: "sportscourt") }

            MyGamesPlaceholderView()
                .tabItem { Label("My Games", systemImage: "calendar") }

            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
    }
}

// MARK: - Games (future slot feed)

private struct GamesPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "No Games Yet",
                systemImage: "sportscourt",
                description: Text("Open pickup games at partner facilities will show up here.")
            )
            .navigationTitle("Games")
        }
    }
}

// MARK: - My Games

private struct MyGamesPlaceholderView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Nothing Booked",
                systemImage: "calendar",
                description: Text("Games you host or RSVP to will appear here.")
            )
            .navigationTitle("My Games")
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
