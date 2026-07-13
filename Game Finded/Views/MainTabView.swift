//
//  MainTabView.swift
//  Game Finded
//
//  The signed-in shell: three tabs. Games and My Games are placeholders for now
//  (Steps 2–3); Profile has a working Sign Out button.
//

import SwiftUI
import Supabase

struct MainTabView: View {
    // One shared games view-model across tabs, so Games and My Games stay in
    // sync (same data, same Realtime subscription, same detail screen).
    @State private var gamesViewModel = GamesViewModel()
    @State private var selection = 0
    @State private var setupProfile: Profile?
    private let profileService = ProfileService()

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
        .task { await maybePromptSetup() }
        // Driven by the item so the sheet always has its content (no blank sheet).
        .sheet(item: $setupProfile) { profile in
            ProfileEditView(profile: profile, welcome: true) { _ in }
        }
    }

    /// Shows the profile setup once per user, right after their first sign-in.
    private func maybePromptSetup() async {
        guard let uid = try? await SupabaseManager.shared.client.auth.session.user.id else { return }
        let key = "profileSetupShown-\(uid.uuidString)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        guard let profile = try? await profileService.fetchMyProfile() else { return }
        UserDefaults.standard.set(true, forKey: key)
        setupProfile = profile
    }
}

// MARK: - Profile

private struct ProfileView: View {
    @Environment(AuthViewModel.self) private var auth

    @State private var profile: Profile?
    @State private var showEdit = false
    @State private var managesFacility = false
    @State private var hostApplication: HostApplication?
    @State private var showApply = false
    private let service = ProfileService()
    private let facilityService = FacilityService()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 16) {
                        InitialsAvatar(
                            name: profile?.displayName ?? "?",
                            imageURL: profile?.avatarURL,
                            size: 64
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile?.displayName ?? "Your profile").font(.headline)
                            if let position = positionLabel {
                                Text(position).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let profile, profile.isHost, profile.hostRatingCount > 0, let rating = profile.hostRating {
                                Label(String(format: "%.1f host rating (%d)", rating, profile.hostRatingCount),
                                      systemImage: "star.fill")
                                    .font(.caption).foregroundStyle(.yellow)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Button("Edit Profile") { showEdit = true }
                        .disabled(profile == nil)
                }

                if profile != nil && profile?.isHost != true {
                    Section("Hosting") {
                        if hostApplication?.status == "pending" {
                            Label("Host application pending review", systemImage: "clock")
                                .foregroundStyle(.secondary)
                        } else {
                            Button {
                                showApply = true
                            } label: {
                                Label(hostApplication?.status == "rejected" ? "Re-apply to host" : "Apply to be a host",
                                      systemImage: "megaphone")
                            }
                        }
                    }
                }

                if managesFacility {
                    Section("Facility") {
                        NavigationLink {
                            FacilityHomeView()
                        } label: {
                            Label("Manage Facility", systemImage: "building.2.fill")
                        }
                    }
                }

                if profile?.isAdmin == true {
                    Section("Admin") {
                        NavigationLink {
                            AdminView()
                        } label: {
                            Label("Admin Tools", systemImage: "lock.shield")
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        Task { await auth.signOut() }
                    } label: {
                        Text("Sign Out")
                    }
                }
            }
            .navigationTitle("Profile")
            .task {
                profile = try? await service.fetchMyProfile()
                managesFacility = !(((try? await facilityService.fetchManagedFacilities()) ?? []).isEmpty)
                if profile?.isHost != true {
                    hostApplication = try? await service.fetchMyHostApplication()
                }
            }
            .sheet(isPresented: $showEdit) {
                if let profile {
                    ProfileEditView(profile: profile) { updated in
                        self.profile = updated
                    }
                }
            }
            .sheet(isPresented: $showApply) {
                ApplyHostSheet {
                    Task { hostApplication = try? await service.fetchMyHostApplication() }
                }
            }
        }
    }

    private var positionLabel: String? {
        switch profile?.preferredPosition {
        case "st": "Striker"
        case "cm": "Midfielder"
        case "cb": "Defender"
        case "gk": "Goalkeeper"
        default: nil
        }
    }
}
