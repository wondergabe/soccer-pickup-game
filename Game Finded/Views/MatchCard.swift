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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            chips
            footer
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
            if let start = match.slot?.startTime {
                Text(start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.primary)
            }
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        if let urlString = match.slot?.facility?.photoURL, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                shape.fill(Brand.primary.opacity(0.15))
            }
            .frame(width: 52, height: 52)
            .clipShape(shape)
        } else {
            shape.fill(Brand.primary.opacity(0.15))
                .frame(width: 52, height: 52)
                .overlay(Image(systemName: "sportscourt.fill").foregroundStyle(Brand.primary))
        }
    }

    private var chips: some View {
        HStack(spacing: 6) {
            if let size = match.slot?.fieldSize {
                TagChip(text: size, systemImage: "sportscourt.fill", tint: Brand.primary)
            }
            TagChip(text: match.skillLabel)
            TagChip(text: match.genderLabel)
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
