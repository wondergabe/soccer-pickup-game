//
//  ScreenshotHost.swift
//  Game Finded
//
//  The DEBUG-only alternate root used to capture App Store screenshots. Reached only
//  when the app is launched with `-screenshots 1`; a `-screen <name>` argument picks
//  which player screen to render. Each screen is the REAL production view, seeded with
//  offline `DemoData` through mock services — no auth, no network, no Supabase.
//
//    xcrun simctl launch <udid> Soccer.Game-Finded -screenshots 1 -screen games
//
//  Screens: games · nearby · mygames · stats · detail · profile
//

#if DEBUG
import SwiftUI

struct ScreenshotHost: View {
    @State private var gamesVM: GamesViewModel
    @State private var statsVM: StatsViewModel
    @State private var auth = AuthViewModel()
    @State private var router = DeepLinkRouter.shared
    @State private var loaded = false

    private let screen: String

    init() {
        _gamesVM = State(initialValue: GamesViewModel(
            matchService: DemoMatchService(),
            slotService: DemoSlotService(),
            profileService: DemoProfileService(),
            statsService: DemoStatsService(),
            session: DemoSession(),
            notifications: DemoNotifications(),
            calendar: DemoCalendar(),
            location: DemoLocation(),
            payments: DemoPaymentService(),
            reviewPrompt: DemoReviewPrompt()
        ))
        _statsVM = State(initialValue: StatsViewModel(
            service: DemoStatsService(),
            profileService: DemoProfileService()
        ))
        screen = UserDefaults.standard.string(forKey: "screen") ?? "games"
    }

    var body: some View {
        Group {
            if loaded {
                content
            } else {
                Brand.background.ignoresSafeArea()
            }
        }
        .environment(auth)
        .environment(router)
        .preferredColorScheme(.light)
        .task {
            guard !loaded else { return }
            await gamesVM.load()
            await statsVM.load()
            loaded = true
        }
    }

    @ViewBuilder
    private var content: some View {
        switch screen {
        case "detail":
            NavigationStack { MatchDetailView(matchId: detailMatchId, viewModel: gamesVM) }
        default:
            tabs
        }
    }

    /// The full five-tab shell, pre-selected to the requested tab so the tab bar reads
    /// as the real app in every screenshot.
    private var tabs: some View {
        TabView(selection: .constant(screen)) {
            GamesView(viewModel: gamesVM)
                .tag("games")
                .tabItem { Label("Games", systemImage: "sportscourt") }

            DiscoveryView(viewModel: gamesVM)
                .tag("nearby")
                .tabItem { Label("Nearby", systemImage: "map.fill") }

            MyGamesView(viewModel: gamesVM)
                .tag("mygames")
                .tabItem { Label("My Games", systemImage: "calendar") }

            StatsView(viewModel: statsVM)
                .tag("stats")
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }

            DemoProfileTab(profile: DemoData.shared.profile)
                .tag("profile")
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
        .tint(Brand.primary)
    }

    /// A game with open spots the player hasn't joined — the most compelling detail
    /// screen (sticky Join CTA, min-to-run confidence bar, full roster).
    private var detailMatchId: UUID {
        let uid = DemoData.shared.userId
        let candidate = gamesVM.matches.first {
            !$0.isJoined(by: uid) && $0.spotsLeft > 0 && $0.minPlayers > 0 && $0.playerCap >= 12
        }
        return (candidate ?? gamesVM.matches.first)?.id ?? UUID()
    }
}

/// A lightweight stand-in for the Profile tab so the five-tab bar is complete. The
/// real Profile screen is a settings list nested privately in MainTabView; this is
/// only here to keep the chrome honest — it isn't a capture target.
private struct DemoProfileTab: View {
    let profile: Profile

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 18) {
                        InitialsAvatar(name: profile.displayName ?? "?", imageURL: nil,
                                       preset: profile.avatarPreset, size: 72)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.displayName ?? "Your profile")
                                .font(.system(size: 24, weight: .heavy)).tracking(-0.3)
                            Text("Striker").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous)
                            .fill(Brand.card).softCardShadow()
                    )
                }
                .padding()
            }
            .background(Brand.background)
            .navigationTitle("Profile")
        }
    }
}
#endif
