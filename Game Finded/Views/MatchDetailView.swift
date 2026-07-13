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

struct MatchDetailView: View {
    let matchId: UUID
    let viewModel: GamesViewModel

    @State private var showJoinSheet = false
    @State private var showDirectionsOptions = false
    @State private var showConfetti = false
    @State private var showStatsSheet = false
    @State private var showRateHost = false
    @State private var showEditGame = false
    @State private var showCancelConfirm = false
    @State private var showLeaveConfirm = false
    @State private var showCalendarError = false
    @State private var hostProfile: Profile?
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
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
                        header(match)
                        chips(match)
                        title(match)
                        if let position = match.waitlistPosition(of: viewModel.currentUserId) {
                            waitlistBanner(position: position)
                        }
                        if match.minPlayers > 0 { confidenceBar(match) }
                        infoGrid(match)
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
                            }
                            .buttonStyle(.bordered)
                        }
                        hostCard(match)
                        playersSection(match)
                        locationSection(match)
                        Color.clear.frame(height: 8)
                    }
                    .padding()
                    .animation(.spring(response: 0.4, dampingFraction: 0.82), value: match.reservations)
                }
                .safeAreaInset(edge: .bottom) { joinBar(match) }
                .sheet(isPresented: $showJoinSheet) {
                    JoinGameSheet(match: match, isWaitlist: match.isFull) { position, note in
                        await viewModel.join(match, position: position, note: note)
                    }
                }
                .sheet(isPresented: $showStatsSheet) {
                    StatsLogSheet(matchId: match.id) {
                        Task { await viewModel.load() }
                    }
                }
                .sheet(isPresented: $showRateHost) {
                    RateHostSheet(hostName: name(for: match.hostId)) { stars in
                        do {
                            try await profileService.rateHost(matchId: match.id, hostId: match.hostId, stars: stars)
                            hostProfile = try? await profileService.fetchProfile(id: match.hostId)
                            await viewModel.load()
                            return true
                        } catch {
                            return false
                        }
                    }
                }
                .task {
                    hostProfile = try? await profileService.fetchProfile(id: match.hostId)
                }
            } else {
                ContentUnavailableView(
                    "Game Unavailable",
                    systemImage: "xmark.circle",
                    description: Text("This game is no longer available.")
                )
            }
        }
        .navigationTitle("Game Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isHostViewing {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showEditGame = true } label: { Label("Edit game", systemImage: "pencil") }
                        Button(role: .destructive) { showCancelConfirm = true } label: {
                            Label("Cancel game", systemImage: "xmark.circle")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .alert("Couldn't add to Calendar", isPresented: $showCalendarError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enable Calendar access for Game Finded in Settings, then try again.")
        }
        .confirmationDialog("Leave this game?", isPresented: $showLeaveConfirm, titleVisibility: .visible) {
            Button("Leave game", role: .destructive) {
                Task { if let match { await viewModel.leave(match) } }
            }
            Button("Stay", role: .cancel) {}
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
                heroGradient
                Image(systemName: "soccerball")
                    .font(.system(size: 90))
                    .foregroundStyle(.white.opacity(0.18))
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            // Legibility scrim behind the text.
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .bottom, endPoint: .center)

            VStack(alignment: .leading, spacing: 2) {
                Text(match.slot?.facility?.name ?? "Pickup Game").font(.title2.bold())
                if let city = match.slot?.facility?.city { Text(city).font(.subheadline) }
            }
            .foregroundStyle(.white)
            .padding()
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var heroGradient: some View {
        LinearGradient(colors: [.green, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - Chips

    private func chips(_ match: Match) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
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
                Chip(text: skillLabel(match.skillLevel))
                Chip(text: genderLabel(match.genderMix))
            }
        }
    }

    // MARK: - Title

    private func title(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(match.slot?.fieldSize ?? "Pickup") \(genderLabel(match.genderMix)) Soccer")
                .font(.title3.bold())
            if let name = match.slot?.facility?.name {
                Label(name, systemImage: "mappin.and.ellipse")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func waitlistBanner(position: Int) -> some View {
        Label(
            "You're #\(position) on the waitlist — we'll move you in automatically if a spot opens.",
            systemImage: "hourglass"
        )
        .font(.footnote)
        .foregroundStyle(.orange)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Minimum-to-run confidence bar

    private func confidenceBar(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(match.meetsMinimum ? "This game is on! 🎉" : "Almost there")
                    .font(.subheadline.bold())
                Spacer()
                Text("\(match.joinedCount)/\(match.minPlayers)")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            ProgressView(
                value: Double(min(match.joinedCount, match.minPlayers)),
                total: Double(match.minPlayers)
            )
            .tint(match.meetsMinimum ? .green : .orange)

            if match.meetsMinimum {
                Label("Enough players to run the game.", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            } else {
                Text("\(match.playersUntilMinimum) more to lock it in!")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Info grid

    private func infoGrid(_ match: Match) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            if let slot = match.slot {
                InfoCard(title: "When",
                         value: slot.startTime.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                         subtitle: relativeDay(slot.startTime))
                InfoCard(title: "Time",
                         value: slot.startTime.formatted(date: .omitted, time: .shortened),
                         subtitle: "Ends \(slot.endTime.formatted(date: .omitted, time: .shortened))")
                InfoCard(title: "Game type",
                         value: slot.fieldSize,
                         subtitle: skillLabel(match.skillLevel))
                InfoCard(title: "Field fee",
                         value: slot.basePrice.formatted(.currency(code: "USD")),
                         subtitle: "Split at payment")
            }
        }
    }

    // MARK: - Description

    private func detailsSection(_ details: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Details").font(.headline)
            Text(details).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Host

    private func hostCard(_ match: Match) -> some View {
        HStack(spacing: 12) {
            InitialsAvatar(name: name(for: match.hostId), imageURL: avatarURL(for: match.hostId), size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your host").font(.caption).foregroundStyle(.secondary)
                Text(name(for: match.hostId)).font(.headline)
                if let profile = hostProfile, profile.hostRatingCount > 0, let rating = profile.hostRating {
                    Label(String(format: "%.1f · %d game%@", rating, profile.hostRatingCount, profile.hostRatingCount == 1 ? "" : "s"),
                          systemImage: "star.fill")
                        .font(.caption).foregroundStyle(.yellow)
                } else {
                    Text("New host").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if canRateHost(match) {
                Button("Rate") { showRateHost = true }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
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
    }

    private func playerRow(_ entry: RosterEntry, match: Match) -> some View {
        let id = entry.playerId
        let viewerIsHost = match.isHosted(by: viewModel.currentUserId)

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                InitialsAvatar(name: name(for: id), imageURL: avatarURL(for: id), size: 32)
                Text(name(for: id))
                if id == match.hostId {
                    Text("Host").font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.tint.opacity(0.15), in: Capsule())
                }
                if id == viewModel.currentUserId {
                    Text("You").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if let position = entry.position, position != "any", !position.isEmpty {
                    let isKeeper = position == "gk"
                    Text(position.uppercased())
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
                    .padding(.leading, 30)
            }
        }
    }

    // MARK: - Location

    @ViewBuilder
    private func locationSection(_ match: Match) -> some View {
        if let facility = match.slot?.facility {
            VStack(alignment: .leading, spacing: 10) {
                Text("Where you'll play").font(.headline)
                if let coordinate = coordinate(for: facility) {
                    Map(initialPosition: .region(MKCoordinateRegion(
                        center: coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                    ))) {
                        Marker(facility.name, coordinate: coordinate)
                    }
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(facility.name).font(.subheadline.bold())
                    if let address = facility.address {
                        Text(address).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let coordinate = coordinate(for: facility) {
                    Button {
                        showDirectionsOptions = true
                    } label: {
                        Label("Get Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                    .font(.subheadline)
                    .confirmationDialog("Get Directions", isPresented: $showDirectionsOptions, titleVisibility: .visible) {
                        Button("Apple Maps") { openInAppleMaps(facility, coordinate: coordinate) }
                        Button("Google Maps") { openInGoogleMaps(facility, coordinate: coordinate) }
                        Button("Cancel", role: .cancel) {}
                    }
                }
            }
        }
    }

    // MARK: - Sticky Join bar

    private func joinBar(_ match: Match) -> some View {
        let joined = match.isJoined(by: viewModel.currentUserId)
        let isHost = match.isHosted(by: viewModel.currentUserId)

        return VStack(spacing: 0) {
            Divider()
            Button {
                if joined {
                    showLeaveConfirm = true
                } else {
                    showJoinSheet = true
                }
            } label: {
                Text(ctaText(match))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(joined ? .red : .accentColor)
            .disabled(isHost)
            .padding()
        }
        .background(.bar)
    }

    private func ctaText(_ match: Match) -> String {
        let userId = viewModel.currentUserId
        if match.isHosted(by: userId) { return "You're hosting this game" }
        if match.isConfirmed(by: userId) { return "Leave game" }
        if let position = match.waitlistPosition(of: userId) { return "Leave waitlist (#\(position))" }
        if match.isFull { return "Join waitlist" }
        return "Join game — Free"
    }

    // MARK: - Names

    private func name(for id: UUID) -> String {
        if let name = viewModel.players[id]?.displayName { return name }
        return id == viewModel.currentUserId ? "You" : "Player"
    }

    private func avatarURL(for id: UUID) -> String? { viewModel.players[id]?.avatarURL }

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
            HStack {
                Button {
                    showStatsSheet = true
                } label: {
                    Label(logged ? "Edit stats" : "Log stats", systemImage: "chart.bar.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                if !isHost && !rated {
                    Button {
                        showRateHost = true
                    } label: {
                        Label("Rate host", systemImage: "star")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .card()
    }

    // MARK: - Helpers

    private func coordinate(for facility: Facility) -> CLLocationCoordinate2D? {
        guard let lat = facility.latitude, let lon = facility.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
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

    private func skillLabel(_ raw: String) -> String {
        switch raw {
        case "beginner": "Beginner"
        case "intermediate": "Intermediate"
        case "advanced": "Advanced"
        default: "All levels"
        }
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

private struct InfoCard: View {
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
