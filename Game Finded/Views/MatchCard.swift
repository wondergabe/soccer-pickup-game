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

    /// "Weekly · City · 3.2 mi" — collapses gracefully when pieces are missing.
    private var subtitle: String? {
        var parts: [String] = []
        if match.slot?.isResidency == true { parts.append("Weekly") }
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
            InitialsAvatar(name: hostName, imageURL: hostProfile?.avatarURL,
                           preset: hostProfile?.avatarPreset, size: 22)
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
            TagChip(text: match.perHeadFeeText,
                    systemImage: match.isPaid ? "creditcard.fill" : nil,
                    tint: match.isPaid ? Brand.primary : .secondary)
            if let promotion = match.pricingPromotionLabel {
                TagChip(text: promotion, systemImage: "tag.fill", tint: Brand.teal)
            }
        }
    }

    // MARK: - Capacity (one cohesive people + fill block)

    /// Two tightly-related rows: who's in (avatars) beside a single contextual accent
    /// pill, then a refined fill bar with the count. One accent instead of a row of
    /// competing labels — which is what made the old version feel tacked on.
    private var capacity: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                AvatarStack(ids: match.confirmed.map(\.playerId), players: players)
                Spacer(minLength: 8)
                contextPill
            }
            HStack(spacing: 10) {
                capacityMeter
                Text("\(match.joinedCount)/\(match.playerCap)")
                    .font(.footnote.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
                    .animation(.snappy, value: match.joinedCount)
                    .fixedSize()
            }
        }
    }

    /// The viewer's own standing when they're in the game, otherwise the fill urgency —
    /// a single, intentional accent that carries all the color.
    @ViewBuilder
    private var contextPill: some View {
        if let status = personalStatus {
            capacityPill(text: status.text, systemImage: status.systemImage, tint: status.tint)
        } else {
            capacityPill(text: urgency.label, systemImage: urgency.systemImage, tint: urgency.tint)
                .contentTransition(.opacity)
                .animation(.snappy, value: urgency)
        }
    }

    private func capacityPill(text: String, systemImage: String?, tint: Color) -> some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption2.weight(.bold))
            }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tint.opacity(0.15), in: Capsule())
    }

    /// A slim, rounded fill bar that tints with urgency (green while there's room,
    /// warm when it's nearly gone) and eases open as spots fill.
    private var capacityMeter: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule()
                    .fill(meterTint.gradient)
                    .frame(width: max(7, geo.size.width * fillFraction))
            }
        }
        .frame(height: 7)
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

    /// The viewer's own standing — never the plain "Full" game state, which the
    /// urgency pill ("Full · waitlist open") already covers with more useful copy.
    private var personalStatus: (text: String, tint: Color, systemImage: String)? {
        if match.isHosted(by: currentUserId) { return ("Hosting", .secondary, "flag.fill") }
        if match.isConfirmed(by: currentUserId) { return ("Joined", Brand.primary, "checkmark.circle.fill") }
        if match.isWaitlisted(by: currentUserId) { return ("Waitlist", .orange, "hourglass") }
        return nil
    }
}
