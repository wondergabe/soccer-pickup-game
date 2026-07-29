//
//  MatchDetailView.swift
//  Game Finded
//
//  The screen you land on when tapping a game: details, the minimum-to-run
//  confidence bar, host, who's going, where it's played, and a sticky Join / Leave
//  action pinned to the bottom.
//
//  Reads the match live from GamesViewModel by id so joining/leaving keeps it in
//  sync. Roster/host display names are fetched separately (they live in profiles).
//

import SwiftUI
import MapKit
import UIKit

struct MatchDetailView: View {
    /// Shared page margin, matched to the hero's negative bleed so every section
    /// lines up on one edge across all iPhone widths.
    private let hPad: CGFloat = 16

    let matchId: UUID
    let viewModel: GamesViewModel

    @State private var showJoinSheet = false
    @State private var showDirectionsOptions = false
    @State private var showConfetti = false
    @State private var showStatsSheet = false
    @State private var showRateHost = false
    @State private var showEditGame = false
    @State private var showCancelConfirm = false
    @State private var showCalendarError = false
    @State private var showHealthTrackingPrimer = false
    @State private var copiedGate = false
    @State private var hostProfile: Profile?
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let profileService = ProfileService()

    private var isHostViewing: Bool {
        match?.isHosted(by: viewModel.currentUserId) ?? false
    }

    private var match: Match? { viewModel.matches.first { $0.id == matchId } }

    var body: some View {
        Group {
            if let match {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if isGameDay(match) {
                            // Game-day (within 3h of start until end): a full-bleed
                            // countdown hero (with who's going) leads, then how to get
                            // there, then the game's identity chips.
                            gameDayHero(match)
                            gettingThereSection(match)
                            VStack(alignment: .leading, spacing: 10) {
                                chips(match)
                                title(match)
                            }
                        } else {
                            header(match)
                            // Chips + title are the game's identity — keep them tight
                            // as a group, set apart from the cards that follow.
                            VStack(alignment: .leading, spacing: 10) {
                                chips(match)
                                title(match)
                            }
                        }
                        hostTrustSummary(match)
                        if let position = match.waitlistPosition(of: viewModel.currentUserId) {
                            waitlistBanner(position: position)
                        }
                        if match.isPendingPayment(by: viewModel.currentUserId) {
                            claimBanner(match)
                        }
                        if viewModel.hasSharedBlockConflict(match) {
                            sharedBlockWarning(match)
                        }
                        if shouldShowHealthTracking(match) {
                            healthTrackingCard(match)
                        }
                        if match.minPlayers > 0 { confidenceBar(match) }
                        infoGrid(match)
                        refundPolicySection(match)
                        // The first-timer anxieties, answered high in the scroll:
                        // what to bring, and exactly where to go.
                        whatToBringSection(match)
                        // On game-day the arrival details are already pinned up top.
                        if !isGameDay(match) { gettingThereSection(match) }
                        if let details = match.description, !details.isEmpty {
                            detailsSection(details)
                        }
                        if isPast(match), match.isConfirmed(by: viewModel.currentUserId) {
                            postGameCard(match)
                        }
                        if !isPast(match), match.isJoined(by: viewModel.currentUserId) {
                            Button {
                                Task {
                                    if await viewModel.addToCalendar(match) == false { showCalendarError = true }
                                }
                            } label: {
                                Label("Add to Calendar", systemImage: "calendar.badge.plus")
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                            }
                            .buttonStyle(.bordered)
                        }
                        hostCard(match)
                        playersSection(match)
                            .padding(.top, 8)
                        helpSafetySection(match)
                            .padding(.top, 8)
                        Color.clear.frame(height: 8)
                    }
                    .padding(.horizontal, hPad)
                    .padding(.bottom)
                    .brandAnimation(value: match.reservations)
                }
                .ignoresSafeArea(edges: .top)
                .background(Brand.background)
                .safeAreaInset(edge: .bottom) { joinBar(match) }
                .sheet(isPresented: $showJoinSheet) {
                    JoinGameSheet(
                        match: match,
                        isWaitlist: match.isFull,
                        joinState: viewModel.joinState(for: match.id),
                        initialPosition: viewModel.prefs.defaultPosition ?? viewModel.playerPosition,
                        onConfirm: { position, note in
                            let succeeded = await viewModel.join(
                                match,
                                position: position,
                                note: note
                            )
                            if succeeded {
                                await viewModel.rememberDefaultPosition(position)
                            }
                            return succeeded
                        },
                        onAddCalendar: { await viewModel.addToCalendar(match) },
                        onDismiss: { viewModel.endReview(match.id) }
                    )
                }
                .sheet(isPresented: $showStatsSheet) {
                    StatsLogSheet(match: match) {
                        // Flip the card to "Edit stats" immediately; the refresh confirms it.
                        viewModel.markStatsLogged(match.id)
                        Task { await viewModel.load() }
                    }
                }
                .sheet(isPresented: $showHealthTrackingPrimer) {
                    if let kickoff = match.slot?.startTime {
                        HealthTrackingPrimerSheet(kickoff: kickoff)
                    }
                }
                .sheet(isPresented: $showRateHost) {
                    RateHostSheet(hostName: name(for: match.hostId)) { stars in
                        guard let hostId = match.hostId else { return false }  // no host to rate
                        do {
                            try await profileService.rateHost(matchId: match.id, hostId: hostId, stars: stars)
                            hostProfile = try? await profileService.fetchProfile(id: hostId)
                            await viewModel.load()
                            return true
                        } catch {
                            return false
                        }
                    }
                }
                .task {
                    if let hostId = match.hostId {
                        hostProfile = try? await profileService.fetchProfile(id: hostId)
                    }
                }
            } else {
                ContentUnavailableView(
                    "Game Unavailable",
                    systemImage: "xmark.circle",
                    description: Text("This game is no longer available.")
                )
                .overlay(alignment: .topLeading) {
                    Button { dismiss() } label: { glassCircle("chevron.left") }
                        .padding(20)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        // Hiding the back button takes the edge-swipe with it; put it back so the
        // hero's glass chevron isn't the only way out.
        .interactivePopGestureEnabled()
        .overlay(alignment: .top) {
            if let match { heroControls(match) }
        }
        .alert("Couldn't add to Calendar", isPresented: $showCalendarError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enable Calendar access for kickr in Settings, then try again.")
        }
        .confirmationDialog(
            "Leave this game?",
            isPresented: Binding(
                get: { viewModel.pendingLeave != nil },
                set: { if !$0 { viewModel.cancelLeave() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Leave game", role: .destructive) { Task { await viewModel.confirmLeave() } }
            Button("Stay", role: .cancel) { viewModel.cancelLeave() }
        } message: {
            Text(leaveRefundMessage)
        }
        .confirmationDialog("Cancel this game?", isPresented: $showCancelConfirm, titleVisibility: .visible) {
            Button("Cancel game", role: .destructive) {
                Task {
                    if let match, await viewModel.cancelMatch(match) {
                        dismiss()
                    }
                }
            }
            Button("Keep game", role: .cancel) {}
        } message: {
            Text("This frees the field slot and removes the game for everyone.")
        }
        .sheet(isPresented: $showEditGame) {
            if let match {
                EditGameSheet(match: match) { skill, gender, cap, minPlayers, description in
                    await viewModel.updateMatch(match, skillLevel: skill, genderMix: gender,
                                                playerCap: cap, minPlayers: minPlayers, description: description)
                }
            }
        }
        .onChange(of: match?.meetsMinimum ?? false) { wasMet, isMet in
            // Celebrate the moment the game locks in (only when a minimum is set).
            if isMet && !wasMet && (match?.minPlayers ?? 0) > 0 {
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

    // MARK: - Game-day layer (within 3h of start until end)

    /// True from 3 hours before kickoff until the game ends — the window where the
    /// screen reorients around "get there now" instead of "should I join".
    private func isGameDay(_ match: Match) -> Bool {
        guard let slot = match.slot else { return false }
        let now = Date()
        return now >= slot.startTime.addingTimeInterval(-3 * 3600) && now <= slot.endTime
    }

    private func shouldShowHealthTracking(_ match: Match) -> Bool {
        guard isGameDay(match), !isPast(match) else { return false }
        return match.isConfirmed(by: viewModel.currentUserId)
            || match.isHosted(by: viewModel.currentUserId)
    }

    private func healthTrackingCard(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Track with Apple Health", systemImage: "heart.fill")
                .font(.headline)
                .foregroundStyle(Brand.primary)
            Text("Start a Soccer workout on your Apple Watch or connected wearable. Your session metrics will appear in the post-game recap.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                Haptics.tap()
                showHealthTrackingPrimer = true
            } label: {
                Label("How to track this game", systemImage: "figure.soccer")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .card()
    }

    /// Full-bleed, brand-gradient game-day hero: a live countdown as the centerpiece,
    /// the facility, and who's going — all in one surface. The gradient gives the
    /// floating glass controls a proper backdrop to sit on (instead of overlapping
    /// white-card text), so the whole top of the screen reads as a single hero.
    @ViewBuilder
    private func gameDayHero(_ match: Match) -> some View {
        if let slot = match.slot {
            ZStack(alignment: .bottomLeading) {
                heroGradient.overlay(alignment: .topTrailing) {
                    Image(systemName: "soccerball")
                        .font(.system(size: 200, weight: .thin))
                        .foregroundStyle(.white.opacity(0.12))
                        .offset(x: 50, y: 20)
                }
                // Keep the bottom copy legible over the brighter top of the gradient.
                LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .bottom, endPoint: .center)

                VStack(alignment: .leading, spacing: 14) {
                    TimelineView(.periodic(from: Date(), by: 1)) { context in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                PulsingDot(color: .white, size: 7)
                                Text(context.date >= slot.startTime ? "IN PROGRESS" : "STARTS SOON")
                                    .font(.caption.weight(.bold)).tracking(0.8)
                            }
                            Text(Self.bigCountdown(to: slot.startTime, now: context.date))
                                .font(.system(size: 52, weight: .heavy)).monospacedDigit()
                                .contentTransition(.numericText())
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(match.slot?.facility?.name ?? "Your game")
                            .font(.title2.weight(.bold)).tracking(-0.3)
                            .fixedSize(horizontal: false, vertical: true)
                        if let city = match.slot?.facility?.city {
                            Text(city).font(.subheadline).opacity(0.9)
                        }
                    }

                    gameDayRosterRow(match)
                }
                .foregroundStyle(.white)
                .padding(22)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 300)
            .clipped()
            // Bleed past the scroll content's horizontal padding to reach the edges.
            .padding(.horizontal, -hPad)
        }
    }

    /// Who's confirmed, folded into the hero. Falls back to a people glyph until the
    /// attendees' profiles load, so it never shows a row of "?" bubbles.
    private func gameDayRosterRow(_ match: Match) -> some View {
        let knownAttendees = match.confirmed.contains { viewModel.players[$0.playerId] != nil }
        return HStack(spacing: 10) {
            if knownAttendees {
                AvatarStack(ids: match.confirmed.map(\.playerId), players: viewModel.players)
            } else {
                Image(systemName: "person.2.fill").font(.subheadline.weight(.semibold))
            }
            Text("\(match.joinedCount) of \(match.playerCap) going")
                .font(.subheadline.weight(.semibold))
                .contentTransition(.numericText())
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white.opacity(0.95))
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: match.reservations)
    }

    /// Share sheet: the https Universal Link, but now carrying a branded
    /// `SharePreview` card so it lands as a polished preview in Messages instead of
    /// a bare domain chip. `forGame` auto-picks an urgent "players needed" card when
    /// the game genuinely needs bodies, otherwise a standard invite. Share as a
    /// floating glass control, matching the back / options chrome so it sits over
    /// either hero cleanly (works on both game-day and non-game-day).
    private func shareControl(_ match: Match) -> some View {
        LinkShareLink(kind: .forGame(match)) {
            glassCircle("square.and.arrow.up")
        }
        .accessibilityLabel("Share game")
    }

    /// "2h 14m" / "45m 12s" / "38s" until kickoff; "Kicked off" once underway.
    private static func bigCountdown(to start: Date, now: Date) -> String {
        let seconds = Int(start.timeIntervalSince(now))
        guard seconds > 0 else { return "Kicked off" }
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        if h >= 1 { return "\(h)h \(m)m" }
        if m >= 1 { return "\(m)m \(s)s" }
        return "\(s)s"
    }

    // MARK: - Header

    private func header(_ match: Match) -> some View {
        ZStack(alignment: .bottomLeading) {
            // Real facility photo when available, gradient otherwise.
            if let urlString = match.slot?.facility?.photoURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    heroGradient
                }
            } else {
                heroGradient.overlay(alignment: .topTrailing) {
                    // Oversized ball watermark, echoing the design's playful chrome.
                    Image(systemName: "soccerball")
                        .font(.system(size: 200, weight: .thin))
                        .foregroundStyle(.white.opacity(0.12))
                        .offset(x: 50, y: 20)
                }
            }

            // Legibility scrim behind the text.
            LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .bottom, endPoint: .center)

            VStack(alignment: .leading, spacing: 4) {
                Text(match.slot?.facility?.name ?? "Pickup Game")
                    .font(.system(size: 30, weight: .heavy))
                    .tracking(-0.5)
                    .fixedSize(horizontal: false, vertical: true)
                if let city = match.slot?.facility?.city {
                    Text(city).font(.title3).opacity(0.92)
                }
            }
            .foregroundStyle(.white)
            .padding(22)
        }
        .frame(minHeight: 210)
        .frame(maxWidth: .infinity)
        .clipped()
        // Bleed past the scroll content's horizontal padding to reach the edges.
        .padding(.horizontal, -hPad)
    }

    /// The design's green → teal → deep-teal pitch gradient (#2FBE6E → #0F9E7A → #0B6E63).
    private var heroGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.184, green: 0.745, blue: 0.431),
                Color(red: 0.059, green: 0.620, blue: 0.478),
                Color(red: 0.043, green: 0.431, blue: 0.388)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Floating liquid-glass controls (back, host menu) over the full-bleed hero.
    /// The GeometryReader reads the REAL top safe-area inset (it must NOT itself
    /// ignore the safe area, or the inset reads 0 and the buttons jam under the
    /// Dynamic Island). We sit them a comfortable gap below that inset.
    @ViewBuilder
    private func heroControls(_ match: Match) -> some View {
        GeometryReader { proxy in
            HStack {
                Button {
                    Haptics.tap()
                    dismiss()
                } label: {
                    glassCircle("chevron.left")
                }
                .accessibilityLabel("Back")
                Spacer()
                HStack(spacing: 10) {
                    shareControl(match)
                    if isHostViewing {
                        Menu {
                            Button { showEditGame = true } label: { Label("Edit game", systemImage: "pencil") }
                            Button(role: .destructive) { showCancelConfirm = true } label: {
                                Label("Cancel game", systemImage: "xmark.circle")
                            }
                        } label: {
                            glassCircle("ellipsis")
                        }
                        .accessibilityLabel("Game options")
                    }
                }
            }
            .padding(.horizontal, 16)
            // Clear the status bar / Dynamic Island by the real inset + a gap.
            .padding(.top, proxy.safeAreaInsets.top + 10)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private func glassCircle(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(.primary)
            // 44pt = comfortable, reliable tap target.
            .frame(width: 44, height: 44)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .contentShape(Circle())
    }

    // MARK: - Chips

    private func chips(_ match: Match) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if match.slot?.isResidency == true {
                    Chip(text: "Weekly", tint: Brand.teal)
                }
                Chip(text: match.perHeadFeeText,
                     tint: Brand.primary)
                if let promotion = match.pricingPromotionLabel {
                    Chip(text: promotion, tint: Brand.teal)
                }
                if match.isFull {
                    Chip(text: "Full", tint: .red)
                } else {
                    Chip(text: "\(match.spotsLeft) spot\(match.spotsLeft == 1 ? "" : "s") left",
                         tint: match.spotsLeft <= 3 ? .orange : .green)
                }
                if let slot = match.slot {
                    Chip(text: durationText(slot))
                    Chip(text: "\(slot.fieldSize) · Indoor")
                }
                Chip(text: match.vibe.chipLabel, tint: Brand.primary)
                Chip(text: genderLabel(match.genderMix))
            }
        }
        // Lateral scroll only, and only when the chips overflow — no vertical wobble.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    // MARK: - Title

    private func title(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(match.slot?.fieldSize ?? "Pickup") \(genderLabel(match.genderMix)) Soccer")
                .font(.title2.bold())
            if let name = match.slot?.facility?.name {
                Label(name, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func waitlistBanner(position: Int) -> some View {
        Label(
            "You’re #\(position) on the waitlist. No charge now; if a spot opens, you’ll have 10 minutes to review and pay.",
            systemImage: "hourglass"
        )
        .font(.footnote)
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func hostTrustSummary(_ match: Match) -> some View {
        let profile = match.hostId.flatMap { viewModel.players[$0] }
        let firstName = (profile?.displayName ?? "Host").split(separator: " ").first.map(String.init) ?? "Host"
        var parts = ["Hosted by \(firstName)"]
        if let rating = profile?.hostRating, (profile?.hostRatingCount ?? 0) > 0 {
            parts.append("\(HostReputation.formatRating(rating)) ★")
        }
        if let hosted = profile?.hostedGamesCount, hosted > 0 {
            parts.append("\(hosted) hosted")
        }
        return Text(parts.joined(separator: " · "))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    // MARK: - Minimum-to-run confidence bar

    private func confidenceBar(_ match: Match) -> some View {
        let filled = min(match.joinedCount, match.minPlayers)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(match.meetsMinimum ? "This game is on! 🎉" : "Almost there")
                    .font(.headline)
                Spacer()
                (Text("\(filled)").foregroundStyle(.primary)
                 + Text("/\(match.minPlayers)").foregroundStyle(Color(.tertiaryLabel)))
                    .font(.subheadline.weight(.semibold))
                    .contentTransition(.numericText())
            }

            SegmentedTracker(total: match.minPlayers, filled: filled, met: match.meetsMinimum)

            if match.meetsMinimum {
                Label("Enough players to run the game.", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(Brand.primary)
            } else {
                Label("\(match.playersUntilMinimum) more to lock it in!", systemImage: "lock.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
        }
        .card()
    }

    // MARK: - Info grid

    private func infoGrid(_ match: Match) -> some View {
        LazyVGrid(
            columns: GameAccessibilityLayout.usesExpandedLayout(dynamicTypeSize)
                ? [GridItem(.flexible())]
                : [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 12
        ) {
            if let slot = match.slot {
                InfoCard(title: "When",
                         value: slot.startTime.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                         subtitle: relativeDay(slot.startTime))
                InfoCard(title: "Time",
                         value: slot.startTime.formatted(date: .omitted, time: .shortened),
                         subtitle: "Ends \(slot.endTime.formatted(date: .omitted, time: .shortened))")
                InfoCard(title: "Game type",
                         value: slot.fieldSize,
                         subtitle: match.vibe.title)
                let refundTier = RefundPolicy(kickoff: slot.startTime).current(now: Date())
                InfoCard(title: "Join fee",
                         value: match.perHeadFeeText,
                         subtitle: match.hasAuthoritativePrice ? refundTier.refundLabel : "Refresh required",
                         subtitleColor: match.hasAuthoritativePrice ? Self.refundColor(refundTier) : .secondary)
            }
        }
    }

    /// Green/red cue for whether cancellation remains refundable.
    private static func refundColor(_ tier: RefundPolicy.Tier) -> Color {
        switch tier {
        case .full: Brand.primary
        case .none: .red
        }
    }

    // MARK: - What to bring ("what do I wear/bring?")

    private func whatToBringSection(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What to bring").font(.headline)
            ForEach(WhatToBring.items(for: match)) { item in
                BringRow(item: item)
            }
        }
        .card()
    }

    // MARK: - Description

    private func detailsSection(_ details: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Details").font(.headline)
            Text(details).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    // MARK: - Host

    @ViewBuilder
    private func hostCard(_ match: Match) -> some View {
        if let hostID = match.hostId,
           hostID != viewModel.currentUserId,
           let player = viewModel.players[hostID] {
            NavigationLink {
                PlayerSafetyProfileView(
                    player: player,
                    context: .host(
                        userID: hostID,
                        displayName: name(for: hostID),
                        matchID: match.id
                    ),
                    sharedGameConflict: viewModel.hasSharedBlockConflict(match),
                    initiallyBlocked: viewModel.isBlocked(hostID),
                    onBoundaryChanged: { await viewModel.loadSafetyBoundaries() }
                )
            } label: {
                hostCardContent(match)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens host profile with private report and block actions")
        } else {
            hostCardContent(match)
        }
    }

    private func hostCardContent(_ match: Match) -> some View {
        let hidden = viewModel.isBlocked(match.hostId)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                if hidden {
                    Image(systemName: "person.crop.circle.badge.xmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                } else {
                    InitialsAvatar(name: name(for: match.hostId), imageURL: avatarURL(for: match.hostId),
                                   preset: avatarPreset(for: match.hostId), size: 44)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your host").font(.caption).foregroundStyle(.secondary)
                    Text(hidden ? "Blocked host" : name(for: match.hostId)).font(.headline)
                    if !hidden {
                        hostReputation
                    }
                }
                Spacer()
                if canRateHost(match) && !hidden {
                    Button("Rate") { showRateHost = true }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                }
            }
            if !hidden, let bio = hostProfile?.bio, !bio.isEmpty {
                Text(bio)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    /// Reliability/experience trust badges (games hosted + rating) — never a skill
    /// signal. Sourced from the pure `HostReputation` model so new signals can slot in.
    @ViewBuilder
    private var hostReputation: some View {
        let badges = HostReputation.badges(
            hostedGames: hostProfile?.hostedGamesCount,
            rating: hostProfile?.hostRating,
            ratingCount: hostProfile?.hostRatingCount ?? 0
        )
        HStack(spacing: 10) {
            ForEach(badges) { badge in
                Label(badge.text, systemImage: badge.systemImage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(badge.isRating ? .yellow : .secondary)
            }
        }
    }

    // MARK: - Players

    private func playersSection(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Players").font(.headline)
                Spacer()
                Text("\(match.joinedCount)/\(match.playerCap)")
                    .font(.subheadline.bold()).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }

            ForEach(match.confirmed, id: \.playerId) { entry in
                playerRow(entry, match: match)
            }

            let waitlisted = match.reservations
                .filter { $0.status == "waitlist" }
                .sorted { ($0.createdAt ?? .distantFuture) < ($1.createdAt ?? .distantFuture) }
            if !waitlisted.isEmpty {
                Text("Waitlist").font(.subheadline.bold()).padding(.top, 4)
                ForEach(Array(waitlisted.enumerated()), id: \.element.playerId) { index, entry in
                    HStack(alignment: .top) {
                        Text("#\(index + 1)").font(.caption.bold()).foregroundStyle(.secondary)
                        playerRow(entry, match: match)
                    }
                }
            }
        }
        .card()
    }

    @ViewBuilder
    private func playerRow(_ entry: RosterEntry, match: Match) -> some View {
        let id = entry.playerId
        if id != viewModel.currentUserId, let player = viewModel.players[id] {
            NavigationLink {
                PlayerSafetyProfileView(
                    player: player,
                    context: .user(
                        userID: id,
                        displayName: name(for: id),
                        matchID: match.id,
                        source: .roster
                    ),
                    sharedGameConflict: viewModel.hasSharedBlockConflict(match),
                    initiallyBlocked: viewModel.isBlocked(id),
                    onBoundaryChanged: { await viewModel.loadSafetyBoundaries() }
                )
            } label: {
                playerRowContent(entry, match: match)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens player profile with private report and block actions")
        } else {
            playerRowContent(entry, match: match)
        }
    }

    private func playerRowContent(_ entry: RosterEntry, match: Match) -> some View {
        let id = entry.playerId
        let viewerIsHost = match.isHosted(by: viewModel.currentUserId)
        let hidden = viewModel.isBlocked(id) && !viewerIsHost
        let gamesPlayed = viewModel.players[id]?.gamesPlayed

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                if hidden {
                    Image(systemName: "person.crop.circle.badge.xmark")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                } else {
                    InitialsAvatar(name: name(for: id), imageURL: avatarURL(for: id),
                                   preset: avatarPreset(for: id), size: 32)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(hidden ? "Blocked player" : name(for: id))
                        if id == match.hostId {
                            Text("Host").font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.tint.opacity(0.15), in: Capsule())
                        }
                        if id == viewModel.currentUserId {
                            Text("You").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    // Light social proof: tenure, not a skill rating.
                    if !hidden {
                        Text(Tenure.badge(gamesPlayed: gamesPlayed))
                            .font(.caption2)
                            .foregroundStyle(Tenure.isNewcomer(gamesPlayed) ? Brand.primary : .secondary)
                    }
                }
                Spacer()
                if !hidden, let position = entry.position, position != .any {
                    let isKeeper = position == .goalkeeper
                    Text(position.shortLabel)
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((isKeeper ? Color.orange : Color.accentColor).opacity(0.15), in: Capsule())
                        .foregroundStyle(isKeeper ? .orange : Color.accentColor)
                }
            }
            .font(.subheadline)

            // The note is only shown to the host.
            if viewerIsHost, let note = entry.note, !note.isEmpty {
                Text("“\(note)”")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 42)
            }
        }
    }

    // MARK: - Getting there ("where exactly do I go?")

    @ViewBuilder
    private func gettingThereSection(_ match: Match) -> some View {
        if let facility = match.slot?.facility {
            let fieldCoord = coordinate(for: facility)
            let parkingCoord = parkingCoordinate(for: facility)

            VStack(alignment: .leading, spacing: 10) {
                Text("Getting there").font(.headline)

                // The exact entrance is the thing first-timers most often can't find.
                if let urlString = facility.entrancePhotoURL, let url = URL(string: urlString) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Look for this entrance").font(.caption).foregroundStyle(.secondary)
                        AsyncImage(url: url) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Rectangle().fill(Color(.tertiarySystemFill))
                        }
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }

                if let fieldCoord {
                    Map(initialPosition: .region(mapRegion(field: fieldCoord, parking: parkingCoord))) {
                        Marker(facility.name, systemImage: "soccerball", coordinate: fieldCoord)
                            .tint(.green)
                        if let parkingCoord {
                            Marker("Parking", systemImage: "car.fill", coordinate: parkingCoord)
                                .tint(.blue)
                        }
                    }
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)

                    if parkingCoord != nil {
                        HStack(spacing: 14) {
                            pinLegend(color: .green, systemImage: "soccerball", text: "Field")
                            pinLegend(color: .blue, systemImage: "car.fill", text: "Parking")
                        }
                        .font(.caption)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(facility.name).font(.subheadline.bold())
                    if let address = facility.address {
                        Text(address).font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                if let note = facility.parkingNote, !note.isEmpty {
                    Label(note, systemImage: "parkingsign")
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                if let code = facility.gateCode, !code.isEmpty {
                    gateCodeRow(code)
                }

                if let fieldCoord {
                    Button {
                        Haptics.tap()
                        showDirectionsOptions = true
                    } label: {
                        Label("Get Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                    }
                    .font(.subheadline)
                    .confirmationDialog("Get Directions", isPresented: $showDirectionsOptions, titleVisibility: .visible) {
                        Button("Apple Maps") { openInAppleMaps(facility, coordinate: fieldCoord) }
                        Button("Google Maps") { openInGoogleMaps(facility, coordinate: fieldCoord) }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
            .card()
        }
    }

    private func pinLegend(color: Color, systemImage: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).foregroundStyle(color)
            Text(text).foregroundStyle(.secondary)
        }
    }

    /// Tappable gate-code chip that copies to the clipboard with a confirming tap.
    private func gateCodeRow(_ code: String) -> some View {
        Button {
            UIPasteboard.general.string = code
            Haptics.success()
            copiedGate = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill").foregroundStyle(Brand.primary).frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Gate code").font(.caption).foregroundStyle(.secondary)
                    Text(code).font(.headline.monospaced())
                }
                Spacer()
                Label(copiedGate ? "Copied" : "Copy",
                      systemImage: copiedGate ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.caption).foregroundStyle(copiedGate ? .green : Brand.primary)
                    .labelStyle(.titleAndIcon)
            }
            .padding(.vertical, 8).padding(.horizontal, 12)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .animation(.snappy, value: copiedGate)
    }

    // MARK: - Sticky Join bar

    private func helpSafetySection(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Help & safety")
                .font(.headline)
            Text("Support for game logistics and private reporting.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            NavigationLink {
                HelpSafetyView(
                    context: .match(match, currentUserID: viewModel.currentUserId)
                )
            } label: {
                Label("Get help with this game", systemImage: "lifepreserver.fill")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }

            NavigationLink {
                SafetyReportView(context: .game(match))
            } label: {
                Label("Report this game privately", systemImage: "exclamationmark.bubble")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }

            if let facility = match.slot?.facility {
                NavigationLink {
                    SafetyReportView(context: .facility(facility, matchID: match.id))
                } label: {
                    Label("Report a facility safety issue", systemImage: "building.2.crop.circle")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                }
            }
        }
        .buttonStyle(.bordered)
        .tint(Brand.primary)
        .font(.subheadline.weight(.semibold))
    }

    private func sharedBlockWarning(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Private safety notice", systemImage: "exclamationmark.shield.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(
                match.isPaid
                    ? SafetyCopy.paidSharedGameWarning
                    : "Someone you blocked is already in this game. Blocking does not remove either person. You can keep your place, leave under the normal policy, or ask kickr to review safe separation options."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            NavigationLink {
                HelpSafetyView(
                    context: .match(match, currentUserID: viewModel.currentUserId),
                    initialCategory: .otherSafety
                )
            } label: {
                Label("Ask about safe separation", systemImage: "lifepreserver")
                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .contain)
    }

    private func joinBar(_ match: Match) -> some View {
        let userId = viewModel.currentUserId
        let isHost = match.isHosted(by: userId)
        let confirmed = match.isConfirmed(by: userId)
        let pending = match.isPendingPayment(by: userId)
        let waitlisted = match.isWaitlisted(by: userId)
        // The glow only breathes when the button is inviting a fresh join / claim.
        let processing = viewModel.joinState(for: match.id).isProcessing
        let glowing = viewModel.hasVerifiedLatest
            && !confirmed && !waitlisted && !isHost
            && !(pending && claimExpired(match))

        return VStack(spacing: 0) {
            Divider()
            VStack(spacing: 10) {
                Button {
                    if !viewModel.hasVerifiedLatest {
                        Task { await viewModel.load() }
                    } else {
                        handlePrimary(
                            match,
                            confirmed: confirmed,
                            pending: pending,
                            waitlisted: waitlisted,
                            isHost: isHost
                        )
                    }
                } label: {
                    Text(ctaText(match))
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .fill(Brand.primary)
                        )
                        .pulsingGlow(Brand.primary, active: glowing)
                }
                .buttonStyle(PressableCardStyle())
                .disabled(
                    isHost || (pending && claimExpired(match))
                        || processing
                )
                .opacity(
                    (isHost || (pending && claimExpired(match))
                        || processing) ? 0.55 : 1
                )

                // Secondary affordances under the primary CTA.
                if confirmed {
                    if viewModel.canUndoJoin(match) {
                        // Quiet full-refund undo, only inside the grace window.
                        Button {
                            Task { await viewModel.leave(match) }
                        } label: {
                            Label("Changed your mind? Full refund", systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.medium))
                        }
                        .tint(Brand.primary)
                        .frame(minHeight: 44)
                    } else {
                        Button("Leave game", role: .destructive) {
                            Task { await viewModel.leave(match) }
                        }
                        .font(.subheadline.weight(.medium))
                        .tint(.red)
                        .frame(minHeight: 44)
                    }
                } else if waitlisted {
                    Button("Leave waitlist", role: .destructive) {
                        Task { await viewModel.leave(match) }
                    }
                    .font(.subheadline.weight(.medium))
                    .tint(.red)
                    .frame(minHeight: 44)
                }
            }
            .padding()
        }
        .background(.bar)
    }

    /// Routes the primary CTA tap to the right flow.
    private func handlePrimary(_ match: Match, confirmed: Bool, pending: Bool, waitlisted: Bool, isHost: Bool) {
        if !viewModel.hasVerifiedLatest {
            Haptics.warning()
            return
        }
        if isHost || confirmed || waitlisted {
            Haptics.tap()   // acknowledgment only; leave/undo live in the secondary row
            return
        }
        if pending {
            if !claimExpired(match) { Task { await viewModel.payForClaim(match) } }
            return
        }
        viewModel.beginReview(match.id)
        showJoinSheet = true
    }

    private func ctaText(_ match: Match) -> String {
        switch viewModel.joinState(for: match.id) {
        case .creatingPayment, .awaitingPayment: return "Opening Apple Pay…"
        case .confirmingReservation: return "Confirming your spot…"
        case .paymentPending: return "Resume payment · \(match.priceAmountText)"
        case .failed: return "Try payment again · \(match.priceAmountText)"
        default: break
        }
        if !viewModel.hasVerifiedLatest { return "Unable to verify · Retry" }
        let userId = viewModel.currentUserId
        if match.isHosted(by: userId) { return "You’re hosting · Your spot is covered" }
        if match.isConfirmed(by: userId) { return "You're In ✓" }
        if match.isPendingPayment(by: userId) {
            return claimExpired(match) ? "Spot went to the next player"
                                       : "Claim your spot · \(match.perHeadFeeText)"
        }
        if let position = match.waitlistPosition(of: userId) { return "You're #\(position) on the waitlist" }
        if match.isFull { return "Join waitlist · pay only if you get in" }
        guard match.hasAuthoritativePrice else { return "Refresh price to join" }
        return "Review & Pay · \(match.priceAmountText)"
    }

    private func claimExpired(_ match: Match) -> Bool {
        guard let deadline = match.claimDeadline(for: viewModel.currentUserId) else { return false }
        return deadline <= Date()
    }

    /// Message under the leave confirmation, sourced from the staged refund preview.
    private var leaveRefundMessage: String {
        guard let pending = viewModel.pendingLeave else { return "" }
        let amount = pending.amount.formatted(.currency(code: "USD"))
        switch pending.tier {
        case .grace, .full: return "You'll get your \(amount) back."
        case .none:         return "Kickoff is within 24 hours, so this cancellation is non-refundable."
        }
    }

    // MARK: - Claim banner (promoted off the waitlist)

    @ViewBuilder
    private func claimBanner(_ match: Match) -> some View {
        if let deadline = match.claimDeadline(for: viewModel.currentUserId), deadline > Date() {
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                Label {
                    Text("A spot opened — claim it by \(deadline.formatted(date: .omitted, time: .shortened)) · \(Self.countdown(to: deadline, now: context.date))")
                } icon: {
                    Image(systemName: "bolt.fill")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Brand.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
        } else {
            Label("This claim window has passed — the spot went to the next player.",
                  systemImage: "clock.badge.xmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private static func countdown(to date: Date, now: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Cancellation policy (refund tiers incl. grace)

    @ViewBuilder
    private func refundPolicySection(_ match: Match) -> some View {
        if match.isPaid, let slot = match.slot {
            let policy = RefundPolicy(kickoff: slot.startTime)
            VStack(alignment: .leading, spacing: 8) {
                Text("Cancellation").font(.headline)
                refundRow("10-minute undo when kickoff is more than 24 hours away", systemImage: "arrow.uturn.backward", tint: Brand.primary)
                refundRow("Full refund until \(policy.fullUntil.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle", tint: Brand.primary)
                refundRow("No refund within 24 hours of kickoff", systemImage: "xmark.circle", tint: .red)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func refundRow(_ text: String, systemImage: String, tint: Color) -> some View {
        Label {
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint)
        }
    }

    // MARK: - Names

    private func name(for id: UUID?) -> String {
        guard let id else { return "Host" }  // hostless game: no host to name yet
        if let name = viewModel.players[id]?.displayName { return name }
        return id == viewModel.currentUserId ? "You" : "Player"
    }

    private func avatarURL(for id: UUID?) -> String? { id.flatMap { viewModel.players[$0]?.avatarURL } }

    private func avatarPreset(for id: UUID?) -> String? { id.flatMap { viewModel.players[$0]?.avatarPreset } }

    private func canRateHost(_ match: Match) -> Bool {
        match.isConfirmed(by: viewModel.currentUserId) && !match.isHosted(by: viewModel.currentUserId)
    }

    private func isPast(_ match: Match) -> Bool {
        (match.slot?.endTime ?? .distantFuture) <= Date()
    }

    @ViewBuilder
    private func postGameCard(_ match: Match) -> some View {
        let logged = viewModel.loggedMatchIds.contains(match.id)
        let rated = viewModel.ratedMatchIds.contains(match.id)
        let isHost = match.isHosted(by: viewModel.currentUserId)

        VStack(alignment: .leading, spacing: 12) {
            Label("Game finished — how'd it go?", systemImage: "flag.checkered")
                .font(.subheadline.bold())
            Group {
                if GameAccessibilityLayout.usesExpandedLayout(dynamicTypeSize) {
                    VStack(spacing: 10) {
                        postGameActionButtons(logged: logged, showRate: !isHost && !rated)
                    }
                } else {
                    HStack {
                        postGameActionButtons(logged: logged, showRate: !isHost && !rated)
                    }
                }
            }

            if !isHost, let hostID = match.hostId {
                NavigationLink {
                    SafetyReportView(
                        context: SafetyReportContext(
                            subjectType: .host,
                            subjectID: hostID,
                            subjectDisplayName: name(for: hostID),
                            matchID: match.id,
                            source: .postGame
                        ),
                        onBoundaryChanged: { await viewModel.loadSafetyBoundaries() }
                    )
                } label: {
                    Label("Report host privately", systemImage: "exclamationmark.bubble")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                }
                .buttonStyle(.bordered)
            }

            // Share the good vibes — a full-time recap card that also links the game
            // so friends can jump into next week's.
            LinkShareLink(kind: .recap(match)) {
                Label("Share recap", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }
            .buttonStyle(.bordered)
            .tint(Brand.primary)

            // Close the loop while the dopamine's high: one tap into next week's game.
            if let next = viewModel.rebookSuggestion(for: match), let start = next.slot?.startTime {
                Divider()
                NavigationLink {
                    MatchDetailView(matchId: next.id, viewModel: viewModel)
                } label: {
                    Label("Same time next week? · \(start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))",
                          systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.primary)
            }
        }
        .card()
    }

    @ViewBuilder
    private func postGameActionButtons(logged: Bool, showRate: Bool) -> some View {
        Button {
            showStatsSheet = true
        } label: {
            Label(logged ? "Edit stats" : "Log stats", systemImage: "chart.bar.fill")
                .frame(maxWidth: .infinity)
                .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
        }
        .buttonStyle(.borderedProminent)

        if showRate {
            Button {
                showRateHost = true
            } label: {
                Label("Rate host", systemImage: "star")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: GameAccessibilityLayout.minimumTapTarget)
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Helpers

    private func coordinate(for facility: Facility) -> CLLocationCoordinate2D? {
        guard let lat = facility.latitude, let lon = facility.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func parkingCoordinate(for facility: Facility) -> CLLocationCoordinate2D? {
        guard let lat = facility.parkingLatitude, let lon = facility.parkingLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// A region centered on the field, widened to fit the parking pin when present.
    private func mapRegion(field: CLLocationCoordinate2D,
                           parking: CLLocationCoordinate2D?) -> MKCoordinateRegion {
        guard let parking else {
            return MKCoordinateRegion(center: field,
                                      span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01))
        }
        let center = CLLocationCoordinate2D(latitude: (field.latitude + parking.latitude) / 2,
                                            longitude: (field.longitude + parking.longitude) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(abs(field.latitude - parking.latitude) * 2.4, 0.006),
            longitudeDelta: max(abs(field.longitude - parking.longitude) * 2.4, 0.006)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    private func openInAppleMaps(_ facility: Facility, coordinate: CLLocationCoordinate2D) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = facility.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    /// Opens Google Maps directions to the facility. This universal link launches
    /// the Google Maps app if it's installed, otherwise Google Maps in the browser.
    private func openInGoogleMaps(_ facility: Facility, coordinate: CLLocationCoordinate2D) {
        let destination = "\(coordinate.latitude),\(coordinate.longitude)"
        var components = URLComponents(string: "https://www.google.com/maps/dir/")
        components?.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: destination)
        ]
        if let url = components?.url {
            openURL(url)
        }
    }

    private func durationText(_ slot: Slot) -> String {
        let minutes = max(0, Int(slot.endTime.timeIntervalSince(slot.startTime) / 60))
        let h = minutes / 60, m = minutes % 60
        if h > 0 && m > 0 { return "\(h)h \(m)m" }
        if h > 0 { return "\(h)h" }
        return "\(m)m"
    }

    private func relativeDay(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide))
    }

    private func genderLabel(_ raw: String) -> String {
        switch raw {
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Co-ed"
        }
    }
}

// MARK: - Small components

private struct Chip: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }
}

/// The "lock it in" tracker: one segment per player needed, filling up as people
/// join. The leading live segment carries a soft shine while the game is still
/// short of its minimum, then the whole bar turns pitch-green once it's on.
private struct SegmentedTracker: View {
    let total: Int
    let filled: Int
    let met: Bool
    @State private var shine = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(total, 1), id: \.self) { index in
                segment(isFilled: index < filled, isLeadingLive: index == filled - 1)
            }
        }
        .animation(.snappy, value: filled)
        .onAppear { shine = true }
    }

    @ViewBuilder
    private func segment(isFilled: Bool, isLeadingLive: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        shape
            .fill(fill(isFilled: isFilled))
            .frame(height: 9)
            .overlay {
                if isFilled && isLeadingLive && !met {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.65), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: 44)
                            .offset(x: shine ? geo.size.width : -44)
                            .animation(.linear(duration: 1.8).repeatForever(autoreverses: false), value: shine)
                    }
                    .clipShape(shape)
                }
            }
    }

    private func fill(isFilled: Bool) -> AnyShapeStyle {
        guard isFilled else { return AnyShapeStyle(Color(.tertiarySystemFill)) }
        if met { return AnyShapeStyle(Brand.primary) }
        return AnyShapeStyle(
            LinearGradient(colors: [Color(red: 1.0, green: 0.624, blue: 0.263),
                                    Color(red: 0.961, green: 0.651, blue: 0.137)],
                           startPoint: .leading, endPoint: .trailing)
        )
    }
}

private struct InfoCard: View {
    let title: String
    let value: String
    let subtitle: String
    var subtitleColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold)).tracking(0.5)
                .foregroundStyle(.tertiary)
            Text(value).font(.title3.bold())
            Text(subtitle).font(.caption.weight(.semibold)).foregroundStyle(subtitleColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Brand.card)
                .softCardShadow()
        )
    }
}

/// One row of the "what to bring" checklist.
private struct BringRow: View {
    let item: WhatToBring.Item

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.systemImage)
                .font(.headline)
                .foregroundStyle(Brand.primary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.subheadline.weight(.medium))
                Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
