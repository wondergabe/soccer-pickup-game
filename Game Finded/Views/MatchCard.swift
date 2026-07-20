//
//  MatchCard.swift
//  Game Finded
//
//  The card used in the Games and My Games feeds: facility + time, format chips,
//  a stacked-avatar roster preview, an urgency-colored player count, and the
//  viewer's status (Joined / Hosting / Waitlist / Full).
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
    /// When provided, shows a one-tap "Join · $X" CTA that goes straight to Apple Pay.
    /// The feed passes this only for quick-join-eligible games.
    var onQuickJoin: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            chips
            footer
            if let onQuickJoin {
                Button(action: onQuickJoin) {
                    Text(match.isPaid ? "Join · \(match.perHeadFeeText)" : "Join — Free")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Brand.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Join this game")
            }
        }
        .card()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(match.slot?.facility?.name ?? "Pickup game")
                    .font(.headline)
                if let city = match.slot?.facility?.city {
                    Text(city).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let onToggleFavorite {
                Button {
                    onToggleFavorite()
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isFavorite ? .pink : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(isFavorite ? "Remove favorite" : "Favorite this facility")
            }
            VStack(alignment: .trailing, spacing: 2) {
                if let start = match.slot?.startTime {
                    Text(start.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.primary)
                }
                if let distanceMiles {
                    Label(Self.mileText(distanceMiles), systemImage: "location.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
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

    private var footer: some View {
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
