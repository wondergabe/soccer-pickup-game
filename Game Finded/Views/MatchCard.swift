//
//  MatchCard.swift
//  Game Finded
//
//  The card used in the Games and My Games feeds. Reads top to bottom the way a
//  player decides: where + when → who's hosting (trust) → the format → how full it
//  is (an animated capacity meter + an honest urgency line) → Review & Pay.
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var urgency: MatchUrgency { MatchUrgency.evaluate(match) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if match.hostId != nil { hostRow }
            chips
            capacity
            primaryCTA
        }
        .card()
    }

    // MARK: - Header (where + when)

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            horizontalHeader
            expandedHeader
        }
    }

    private var horizontalHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail
            facilitySummary
            Spacer()
            if let onToggleFavorite { favoriteButton(onToggleFavorite) }
            if let start = match.slot?.startTime {
                Text(timeText(start))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primary)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var expandedHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                thumbnail
                facilitySummary
                Spacer(minLength: 4)
                if let onToggleFavorite { favoriteButton(onToggleFavorite) }
            }
            if let start = match.slot?.startTime {
                Label(timeText(start), systemImage: "clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primary)
            }
        }
    }

    private var facilitySummary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(match.slot?.facility?.name ?? "Pickup game")
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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

    /// Every card carries its own date and kickoff, even inside a day section.
    private func timeText(_ start: Date) -> String {
        start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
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
                .frame(width: 44, height: 44)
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
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) {
                hostIdentity
                Spacer(minLength: 8)
                hostTrustBadge
            }
            VStack(alignment: .leading, spacing: 6) {
                hostIdentity
                hostTrustBadge
            }
        }
        .font(.caption)
    }

    private var hostIdentity: some View {
        HStack(spacing: 7) {
            InitialsAvatar(name: hostName, imageURL: hostProfile?.avatarURL,
                           preset: hostProfile?.avatarPreset, size: 22)
            Text("Hosted by \(Text(hostFirstName).fontWeight(.semibold))")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
        }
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
            let hosted = hostProfile?.hostedGamesCount ?? 0
            Text("\(HostReputation.formatRating(rating)) ★\(hosted > 0 ? " · \(hosted) hosted" : "")")
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
        } else if let hosted = hostProfile?.hostedGamesCount, hosted > 0 {
            Text("\(hosted) hosted").foregroundStyle(.secondary)
        } else {
            Label("New host", systemImage: "sparkles")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Format chips

    private var chips: some View {
        WrappingHStack(spacing: dynamicTypeSize.isAccessibilitySize ? 8 : 6) {
            if let size = match.slot?.fieldSize {
                TagChip(text: size, systemImage: "sportscourt.fill", tint: Brand.primary)
            }
            TagChip(text: match.genderLabel)
            TagChip(text: match.vibe.title)
            // Cost up front, so it isn't a surprise at the Join sheet.
            TagChip(text: match.perHeadFeeText,
                    systemImage: "creditcard.fill",
                    tint: Brand.primary)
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
        if match.isHosted(by: currentUserId) {
            return ("Hosting · Your spot is covered", .secondary, "flag.fill")
        }
        if match.isConfirmed(by: currentUserId) { return ("Joined", Brand.primary, "checkmark.circle.fill") }
        if match.isWaitlisted(by: currentUserId) { return ("Waitlist", .orange, "hourglass") }
        return nil
    }

    private var primaryCTA: some View {
        HStack(spacing: 6) {
            Image(systemName: match.isHosted(by: currentUserId) ? "flag.fill" : "arrow.right")
                .font(.footnote.weight(.bold))
            Text(primaryCTAText).font(.subheadline.bold())
        }
        .foregroundStyle(match.isHosted(by: currentUserId) ? Color.secondary : Color.white)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 44)
        .background(
            match.isHosted(by: currentUserId) ? Color(.secondarySystemFill) : Brand.primary,
            in: Capsule()
        )
        .accessibilityLabel(primaryCTAText)
    }

    private var primaryCTAText: String {
        if match.isHosted(by: currentUserId) { return "Hosting · Your spot is covered" }
        if match.isJoined(by: currentUserId) || match.isFull { return "View game" }
        return "Review & Pay · \(match.priceAmountText)"
    }
}
