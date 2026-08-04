//
//  MainTabView.swift
//  Game Finded
//
//  The signed-in five-tab app shell.
//

import SwiftUI
import Supabase

struct MainTabView: View {
    @Environment(AuthViewModel.self) private var auth
    @Environment(DeepLinkRouter.self) private var router
    // One shared games view-model across tabs, so Games and My Games stay in
    // sync (same data, same Realtime subscription, same detail screen).
    @State private var gamesViewModel = GamesViewModel()
    @State private var selection = 0
    @State private var showOnboarding = false

    var body: some View {
        TabView(selection: $selection) {
            GamesView(viewModel: gamesViewModel)
                .tabBarContentInset()
                .tag(0)
                .tabItem { Label("Games", systemImage: "sportscourt") }

            DiscoveryView(viewModel: gamesViewModel)
                .tabBarContentInset()
                .tag(1)
                .tabItem { Label("Nearby", systemImage: "map.fill") }

            MyGamesView(viewModel: gamesViewModel)
                .tabBarContentInset()
                .tag(2)
                .tabItem { Label("My Games", systemImage: "calendar") }

            StatsView()
                .tabBarContentInset()
                .tag(3)
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }

            ProfileView(onBoundaryChanged: {
                await gamesViewModel.loadSafetyBoundaries()
            })
                .tabBarContentInset()
                .tag(4)
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
        }
        .tint(Brand.primary)
        .sensoryFeedback(.selection, trigger: selection)
        .task {
            await gamesViewModel.load()
            await gamesViewModel.loadSafetyBoundaries()
            gamesViewModel.startRealtime()
            await gamesViewModel.requestLocation()
        }
        // First-run guide: only for a brand-new account created this session (never
        // for a returning player who just signed in).
        .task { if auth.justSignedUp { showOnboarding = true } }
        .onChange(of: auth.justSignedUp) { _, isNew in if isNew { showOnboarding = true } }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingFlowView(
                onFinished: {
                    showOnboarding = false
                    auth.acknowledgeOnboarding()
                    Task { await gamesViewModel.load() }
                },
                onSignIn: {
                    // Returning player — bail to the auth screen to log into their account.
                    showOnboarding = false
                    auth.acknowledgeOnboarding()
                    Task { await auth.signOut() }
                },
                prefilledName: auth.pendingAppleName
            )
        }
        // Deep link / notification tap → open the match. Consumes the pending id from
        // the shared router (also fires for links followed while signed out).
        .fullScreenCover(isPresented: Binding(
            get: { router.pendingMatchId != nil },
            set: { if !$0 { router.pendingMatchId = nil } }
        )) {
            if let matchId = router.pendingMatchId {
                NavigationStack {
                    MatchDetailView(matchId: matchId, viewModel: gamesViewModel)
                }
                .task { await gamesViewModel.ensureLoaded(matchId: matchId) }
            }
        }
    }

}

// MARK: - Floating tab-bar clearance

private extension View {
    /// The floating tab bar visually overlaps its tab's root view on current iOS.
    /// Reserve a shared strip in every tab so the final row/action can scroll fully
    /// above the glass bar instead of fixing each screen independently.
    func tabBarContentInset() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: 64)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Profile

private struct ProfileView: View {
    let onBoundaryChanged: @MainActor @Sendable () async -> Void
    @Environment(AuthViewModel.self) private var auth
    @State private var viewModel = ProfileViewModel()
    @State private var showEdit = false
    @State private var showApply = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    identityCard

                    if case .error(let message) = viewModel.state {
                        Text(message)
                            .font(.footnote).foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Account
                    SettingsCard {
                        SettingsRow(title: "Edit Profile", systemImage: "pencil") { showEdit = true }
                            .disabled(viewModel.profile == nil)
                        NavigationLink {
                            PaymentHistoryView()
                        } label: {
                            SettingsRowLabel(title: "Payment History", systemImage: "creditcard")
                        }
                        .buttonStyle(.plain)
                        NavigationLink {
                            HelpSafetyView(onBoundaryChanged: onBoundaryChanged)
                        } label: {
                            SettingsRowLabel(title: "Help & Safety", systemImage: "lifepreserver.fill")
                        }
                        .buttonStyle(.plain)
                        NavigationLink {
                            AccountDeletionView()
                        } label: {
                            SettingsRowLabel(
                                title: "Account & Privacy",
                                systemImage: "person.crop.circle.badge.minus"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Facility — live reporting + demand-backed weekly-game approval.
                    if viewModel.managesFacilities {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel("FACILITY")
                            SettingsCard {
                                NavigationLink {
                                    FacilityAdminView(facilities: viewModel.managedFacilities)
                                } label: {
                                    SettingsRowLabel(title: viewModel.facilityRowTitle,
                                                     systemImage: "building.2.fill")
                                }
                                .buttonStyle(.plain)
                                NavigationLink {
                                    SupportOperationsView()
                                } label: {
                                    SettingsRowLabel(
                                        title: "Support operations",
                                        systemImage: "person.2.badge.gearshape.fill"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Revenue assurance is intentionally administrator-only. The
                    // screen fetches its operational projection from Supabase after
                    // RLS verifies the signed-in account; no findings ship in-app.
                    if viewModel.profile?.isAdmin == true {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel("OPERATIONS")
                            SettingsCard {
                                NavigationLink {
                                    FacilityManagerApprovalsView(
                                        facilities: viewModel.managedFacilities
                                    )
                                } label: {
                                    SettingsRowLabel(
                                        title: "Facility managers",
                                        systemImage: "person.2.badge.gearshape.fill"
                                    )
                                }
                                .buttonStyle(.plain)
                                NavigationLink {
                                    ReconciliationView()
                                } label: {
                                    SettingsRowLabel(
                                        title: "Revenue assurance",
                                        systemImage: "checkmark.shield.fill"
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Hosting
                    if viewModel.profile != nil && !viewModel.isHost {
                        VStack(alignment: .leading, spacing: 10) {
                            sectionLabel("HOSTING")
                            SettingsCard {
                                SettingsRow(title: viewModel.applyButtonTitle,
                                            systemImage: "megaphone.fill",
                                            titleColor: Brand.primary) { showApply = true }
                            }
                        }
                    }

                    // Share kickr — polished per-type link cards for Messages et al.
                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("SHARE KICKR")
                        SettingsCard {
                            LinkShareLink(kind: .invite(referrerName: viewModel.profile?.displayName)) {
                                SettingsRowLabel(title: "Invite friends", systemImage: "person.2.fill")
                            }
                            .buttonStyle(.plain)
                            LinkShareLink(kind: .becomeHost(referrerName: viewModel.profile?.displayName)) {
                                SettingsRowLabel(title: "Recruit a host", systemImage: "megaphone.fill")
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // About — the agreements a player signed up under. Read in
                    // app rather than punted to Safari: they must stay reachable
                    // offline, and the version shown here is the version we
                    // recorded them accepting.
                    VStack(alignment: .leading, spacing: 10) {
                        sectionLabel("ABOUT")
                        SettingsCard {
                            ForEach(LegalDocument.allCases) { document in
                                NavigationLink {
                                    LegalDocumentView(document: document)
                                } label: {
                                    SettingsRowLabel(title: document.title,
                                                     systemImage: document.systemImage)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    SettingsCard {
                        SettingsRow(title: "Sign Out",
                                    systemImage: "rectangle.portrait.and.arrow.right",
                                    tint: .red,
                                    showsChevron: false,
                                    titleColor: .red) {
                            Task { await auth.signOut() }
                        }
                    }

                    legalFooter
                }
                .padding(.horizontal)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .background(Brand.background)
            .navigationTitle("Profile")
            .refreshable { await viewModel.load() }
            .task { await viewModel.load() }
            .sheet(isPresented: $showEdit) {
                if let profile = viewModel.profile {
                    ProfileEditView(profile: profile) { updated in
                        viewModel.profileWasUpdated(updated)
                    }
                }
            }
            .sheet(isPresented: $showApply) {
                ApplyHostSheet { draft in
                    await viewModel.submitHostApplication(draft)
                }
            }
        }
    }

    // MARK: - Identity

    private var identityCard: some View {
        HStack(spacing: 18) {
            InitialsAvatar(
                name: viewModel.profile?.displayName ?? "?",
                imageURL: viewModel.profile?.avatarURL,
                preset: viewModel.profile?.avatarPreset,
                size: 72
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.profile?.displayName ?? "Your profile")
                    .font(.system(size: 24, weight: .heavy)).tracking(-0.3)
                Text(viewModel.preferredPositionLabel ?? "No preferred position")
                    .font(.subheadline).foregroundStyle(.secondary)
                if let profile = viewModel.profile, profile.isHost,
                   profile.hostRatingCount > 0, let rating = profile.hostRating {
                    Label(String(format: "%.1f host rating (%d)", rating, profile.hostRatingCount),
                          systemImage: "star.fill")
                        .font(.caption).foregroundStyle(.yellow)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: Brand.cornerRadius, style: .continuous)
                .fill(Brand.card)
                .softCardShadow()
        )
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.bold)).tracking(0.5)
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    // MARK: - Legal

    /// Who actually operates the app, plus the copyright + build. Small print by
    /// design, but always reachable — this is the only screen that names the
    /// company, so it stays below Sign Out where players expect it.
    private var legalFooter: some View {
        VStack(spacing: 4) {
            Text(AppLegal.operatorLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(AppLegal.footerLine)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settings surfaces

/// A grouped, rounded settings surface. Rows placed inside are separated by
/// inset hairlines, mirroring an iOS inset-grouped list but on the redesign's
/// shadowed card ground.
private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Brand.card)
                .softCardShadow()
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// The visual content of a settings row: a tinted icon tile, a title, and an
/// optional chevron. Reused by both tappable buttons and NavigationLinks.
private struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    var tint: Color = Brand.primary
    var showsChevron = true
    var titleColor: Color? = nil

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint == .secondary ? Color.secondary : tint)
                .frame(width: 32, height: 32)
                .background((tint == .secondary ? Color.secondary : tint).opacity(0.15),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title)
                .font(.body)
                .fontWeight(titleColor == nil ? .regular : .semibold)
                .foregroundStyle(titleColor ?? .primary)
            Spacer(minLength: 8)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .contentShape(Rectangle())
    }
}

private struct SettingsRow: View {
    let title: String
    let systemImage: String
    var tint: Color = Brand.primary
    var showsChevron = true
    var titleColor: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRowLabel(title: title, systemImage: systemImage, tint: tint,
                             showsChevron: showsChevron, titleColor: titleColor)
        }
        .buttonStyle(.plain)
    }
}
