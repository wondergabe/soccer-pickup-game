//
//  MatchCard.swift
//  Game Finded
//
//  The card used in the Games and My Games feeds. Reads top to bottom the way a
//  player decides: where + when → who's hosting (trust) → the format → how full it
//  is (an animated capacity meter + an honest urgency line) → a one-tap Quick Join.
//  Interaction haptics live here so favoriting/joining feel instant, not gated on
//  the network round-trip.
//

import SwiftUI

struct MatchCard: View {
    let match: Match
    let currentUserId: UUID?
    let players: [UUID: PlayerProfile]
    /// Straight-line distance to the facility, shown when near-me sorting is on.
    var distanceMiles: Double? = nil
    /// Whether this game's facility is favorited. When `onToggleFavorite` is nil the
    /// heart is hidden entirely (e.g. feeds that don't offer favoriting).
    var isFavorite = false
    var onToggleFavorite: (() -> Void)? = nil
    /// When provided, shows a one-tap "Quick Join · $X" CTA that goes straight to
    /// Apple Pay. The feed passes this only for quick-join-eligible games.
    var onQuickJoin: (() -> Void)? = nil

    private var urgency: MatchUrgency { MatchUrgency.evaluate(match) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if match.hostId != nil { hostRow }
            chips
            capacity
            if let onQuickJoin {
                Button {
                    // Instant press ack; the VM fires the signature "you're in" swell
                    // once the join (or Apple Pay) actually lands.
                    Haptics.tap()
                    onQuickJoin()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill").font(.footnote.weight(.bold))
                        Text(match.isPaid ? "Quick Join · \(match.perHeadFeeText)" : "Quick Join — Free")
                            .font(.subheadline.bold())
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Brand.primary, in: Capsule())
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityLabel(match.isPaid ? "Quick join for \(match.perHeadFeeText)" : "Quick join, free")
            }
        }
        .card()
    }

    // MARK: - Header (where + when)

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(match.slot?.facility?.name ?? "Pickup game")
                    .font(.headline)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let onToggleFavorite { favoriteButton(onToggleFavorite) }
            if let start = match.slot?.startTime {
                Text(timeText(start))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primary)
            }
        }
    }

    /// "City · 3.2 mi" — collapses gracefully when either piece is missing.
    private var subtitle: String? {
        var parts: [String] = []
        if let city = match.slot?.facility?.city { parts.append(city) }
        if let distanceMiles { parts.append(Self.mileText(distanceMiles)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Time-of-day normally; prefixes the weekday in the flattened near-me list where
    /// there are no day headers to anchor it (e.g. "Sat 7:00 PM").
    private func timeText(_ start: Date) -> String {
        distanceMiles != nil
            ? start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
            : start.formatted(date: .omitted, time: .shortened)
    }

    private func favoriteButton(_ toggle: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()   // crisp, immediate — the VM confirmation follows on the network
            toggle()
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isFavorite ? .pink : Color.secondary)
                .symbolEffect(.bounce, value: isFavorite)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isFavorite ? "Remove favorite" : "Favorite this facility")
    }

    /// Compact miles: "0.4 mi", "3.2 mi", "18 mi".
    static func mileText(_ miles: Double) -> String {
        let value = miles < 10 ? String(format: "%.1f", miles) : String(Int(miles.rounded()))
        return "\(value) mi"
    }

    @ViewBuilder
    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if let urlString = match.slot?.facility?.photoURL, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                shape.fill(Brand.primary.opacity(0.15))
            }
            .frame(width: 54, height: 54)
            .clipShape(shape)
        } else {
            shape.fill(Brand.primary.opacity(0.15))
                .frame(width: 54, height: 54)
                .overlay(Image(systemName: "sportscourt").font(.system(size: 24)).foregroundStyle(Brand.primary))
        }
    }

    // MARK: - Host (who's running it)

    /// A single, quiet line answering "who's hosting?" — avatar, name, and one trust
    /// badge (rating → games hosted → "New host"). Reliability + experience only.
    private var hostRow: some View {
        HStack(spacing: 7) {
            InitialsAvatar(name: hostName, imageURL: hostProfile?.avatarURL, size: 22)
            Text("Hosted by \(Text(hostFirstName).fontWeight(.semibold))")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            hostTrustBadge
        }
        .font(.caption)
        .lineLimit(1)
    }

    private var hostProfile: PlayerProfile? {
        match.hostId.flatMap { players[$0] }
    }

    private var hostName: String { hostProfile?.displayName ?? "Host" }
    private var hostFirstName: String {
        hostName.split(separator: " ").first.map(String.init) ?? hostName
    }

    @ViewBuilder
    private var hostTrustBadge: some View {
        if let rating = hostProfile?.hostRating, (hostProfile?.hostRatingCount ?? 0) > 0 {
            Label {
                Text("\(HostReputation.formatRating(rating)) · \(hostProfile?.hostRatingCount ?? 0)")
                    .fontWeight(.semibold)
            } icon: {
                Image(systemName: "star.fill")
            }
            .foregroundStyle(.yellow)
        } else if let hosted = hostProfile?.hostedGamesCount, hosted > 0 {
            Label("\(hosted) hosted", systemImage: "sportscourt.fill")
                .foregroundStyle(.secondary)
        } else {
            Label("New host", systemImage: "sparkles")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Format chips

    private var chips: some View {
        HStack(spacing: 6) {
            if let size = match.slot?.fieldSize {
                TagChip(text: size, systemImage: "sportscourt.fill", tint: Brand.primary)
            }
            TagChip(text: match.vibe.chipLabel)
            TagChip(text: match.genderLabel)
            // Cost up front, so it isn't a surprise at the Join sheet.
            TagChip(text: match.isPaid ? match.perHeadFee.formatted(.currency(code: "USD")) : "Free",
                    systemImage: match.isPaid ? "creditcard.fill" : nil,
                    tint: match.isPaid ? Brand.primary : .secondary)
        }
    }

    // MARK: - Capacity (how full — meter + honest urgency line)

    private var capacity: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AvatarStack(ids: match.confirmed.map(\.playerId), players: players)
                Spacer()
                if let status = statusText {
                    Text(status.text)
                        .font(.caption.bold())
                        .foregroundStyle(status.color)
                }
                HStack(spacing: 4) {
                    Image(systemName: "person.2.fill")
                    Text("\(match.joinedCount)/\(match.playerCap)")
                        .contentTransition(.numericText())
                }
                .font(.subheadline.bold())
                .foregroundStyle(countColor)
                .animation(.snappy, value: match.joinedCount)
            }

            capacityMeter

            HStack(spacing: 5) {
                if let image = urgency.systemImage {
                    Image(systemName: image).font(.caption2.weight(.bold))
                }
                Text(urgency.label)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(urgency.tint)
            .contentTransition(.opacity)
            .animation(.snappy, value: urgency)
        }
    }

    /// A slim track that fills to the occupied fraction and tints with urgency —
    /// green while there's room, warm when it's nearly gone. Animates as spots fill.
    private var capacityMeter: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule()
                    .fill(meterTint)
                    .frame(width: max(6, geo.size.width * fillFraction))
            }
        }
        .frame(height: 6)
        .animation(.snappy, value: fillFraction)
        .accessibilityHidden(true)
    }

    private var fillFraction: Double {
        guard match.playerCap > 0 else { return 0 }
        return min(1, Double(match.occupiedCount) / Double(match.playerCap))
    }

    private var meterTint: Color {
        urgency.level == .critical ? Brand.games : Brand.primary
    }

    private var statusText: (text: String, color: Color)? {
        if match.isHosted(by: currentUserId) { return ("Hosting", .secondary) }
        if match.isConfirmed(by: currentUserId) { return ("Joined", Brand.primary) }
        if match.isWaitlisted(by: currentUserId) { return ("Waitlist", .orange) }
        if match.isFull { return ("Full", .red) }
        return nil
    }

    private var countColor: Color {
        if match.isFull { return .red }
        if match.spotsLeft <= 3 { return .orange }
        return .primary
    }
}
