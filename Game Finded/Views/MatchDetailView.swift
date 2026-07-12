//
//  MatchDetailView.swift
//  Game Finded
//
//  The screen you land on when tapping a game in the feed: the details, who's
//  going, where it's played, and a sticky Join / Leave action pinned to the bottom.
//
//  It reads the match live from GamesViewModel by id, so joining/leaving (and later
//  realtime updates) keep this screen in sync without passing a stale copy around.
//

import SwiftUI
import MapKit

struct MatchDetailView: View {
    let matchId: UUID
    let viewModel: GamesViewModel

    private var match: Match? { viewModel.matches.first { $0.id == matchId } }

    var body: some View {
        Group {
            if let match {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(match)
                        chips(match)
                        title(match)
                        infoGrid(match)
                        playersSection(match)
                        locationSection(match)
                        Color.clear.frame(height: 8)
                    }
                    .padding()
                }
                .safeAreaInset(edge: .bottom) { joinBar(match) }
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
    }

    // MARK: - Header

    private func header(_ match: Match) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.green, .teal],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "soccerball")
                .font(.system(size: 90))
                .foregroundStyle(.white.opacity(0.18))
                .padding()
                .frame(maxWidth: .infinity, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(match.slot?.facility?.name ?? "Pickup Game")
                    .font(.title2.bold())
                if let city = match.slot?.facility?.city {
                    Text(city).font(.subheadline)
                }
            }
            .foregroundStyle(.white)
            .padding()
        }
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 16))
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
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Info grid

    private func infoGrid(_ match: Match) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            if let slot = match.slot {
                InfoCard(title: "When",
                         value: slot.startTime.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                         subtitle: relativeDay(slot.startTime))
                InfoCard(title: "Time",
                         value: "\(slot.startTime.formatted(date: .omitted, time: .shortened))",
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

    // MARK: - Players

    private func playersSection(_ match: Match) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Players").font(.headline)
                Spacer()
                Text("\(match.joinedCount)/\(match.playerCap)")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                ForEach(0..<min(match.joinedCount, 12), id: \.self) { _ in
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundStyle(.tint)
                }
                ForEach(0..<min(match.spotsLeft, 12), id: \.self) { _ in
                    Image(systemName: "person.crop.circle.badge.plus")
                        .foregroundStyle(.secondary.opacity(0.4))
                }
            }
            .font(.title3)

            if match.isJoined(by: viewModel.currentUserId) {
                Label("You're in this game", systemImage: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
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
                        openInMaps(facility, coordinate: coordinate)
                    } label: {
                        Label("Open in Maps", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                    .font(.subheadline)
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
                Task { await viewModel.toggleJoin(match) }
            } label: {
                Text(ctaText(joined: joined, isHost: isHost, isFull: match.isFull))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(joined ? .red : .accentColor)
            .disabled(isHost || (match.isFull && !joined))
            .padding()
        }
        .background(.bar)
    }

    private func ctaText(joined: Bool, isHost: Bool, isFull: Bool) -> String {
        if isHost { return "You're hosting this game" }
        if joined { return "Leave game" }
        if isFull { return "Game is full" }
        return "Join game — Free"
    }

    // MARK: - Helpers

    private func coordinate(for facility: Facility) -> CLLocationCoordinate2D? {
        guard let lat = facility.latitude, let lon = facility.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func openInMaps(_ facility: Facility, coordinate: CLLocationCoordinate2D) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = facility.name
        item.openInMaps()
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
            Text(title.uppercased())
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
