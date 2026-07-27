//
//  ShareCard.swift
//  Game Finded
//
//  The branded card that becomes the link-preview image travelling inside an
//  iMessage (and any other share target). One `ShareCard` per `ShareLinkKind`,
//  rasterized by `ShareCardRenderer` into the `Image` we hand to `SharePreview`.
//
//  Sized 1200×630 — the 1.91:1 ratio Messages / Open Graph crop link images to —
//  and drawn entirely in points so `ImageRenderer` produces a crisp, self-contained
//  bitmap with no on-screen layout, no network, and no external assets.
//

import SwiftUI

struct ShareCard: View {
    let kind: ShareLinkKind

    /// The canonical link-preview canvas (1.91:1).
    static let size = CGSize(width: 1200, height: 630)

    var body: some View {
        ZStack(alignment: .topLeading) {
            gradient

            // Oversized motif watermark, echoing the app's playful chrome.
            Image(systemName: kind.cardSymbol)
                .font(.system(size: 460, weight: .semibold))
                .foregroundStyle(.white.opacity(0.10))
                .rotationEffect(.degrees(-12))
                .offset(x: 620, y: 150)
                .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
                .clipped()

            // Legibility scrim so text stays crisp over the motif.
            LinearGradient(colors: [.black.opacity(0.28), .clear],
                           startPoint: .bottomLeading, endPoint: .topTrailing)

            VStack(alignment: .leading, spacing: 0) {
                brandRow
                Spacer(minLength: 0)
                content
            }
            .padding(72)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Brand.ink)
        .environment(\.colorScheme, .light)
    }

    // MARK: - Sections

    private var brandRow: some View {
        HStack(spacing: 18) {
            BrandMark(size: 72)
            Text("kickr")
                .font(.system(size: 56, weight: .heavy))
                .tracking(-2.5)
                .foregroundStyle(.white)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(kind.cardBadge)
                .font(.system(size: 27, weight: .bold))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.85))

            Text(kind.cardTitle)
                .font(.system(size: 78, weight: .heavy))
                .tracking(-1.5)
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle = kind.cardSubtitle {
                Text(subtitle)
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let footnote = kind.cardFootnote {
                HStack(spacing: 12) {
                    Image(systemName: kind.cardSymbol)
                        .font(.system(size: 26, weight: .semibold))
                    Text(footnote)
                        .font(.system(size: 30, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.top, 6)
            }
        }
    }

    // MARK: - Palette

    /// Maps the model's SwiftUI-free `Tone` to a brand gradient. Each link type
    /// wears its own so the preview is recognizable at a glance.
    private var gradient: LinearGradient {
        let colors: [Color]
        switch kind.tone {
        case .pitch:  colors = [Brand.greenLite, Brand.teal]
        case .rally:  colors = [Color(hex: "#FF9F45"), Brand.destructive]
        case .invite: colors = [Brand.greenLite, Brand.assists]
        case .host:   colors = [Brand.teal, Brand.ink]
        case .recap:  colors = [Brand.primaryDeep, Brand.teal]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Rasterizer

/// Rasterizes a `ShareCard` into an `Image` for `SharePreview`. `@MainActor`
/// because `ImageRenderer` must build its snapshot on the main actor; returns nil
/// only if the platform can't produce a bitmap (never expected on iOS).
@MainActor
enum ShareCardRenderer {
    static func image(for kind: ShareLinkKind) -> Image? {
        let renderer = ImageRenderer(content: ShareCard(kind: kind))
        // 2× so the share-sheet header and Messages preview stay crisp on Retina.
        renderer.scale = 2
        renderer.isOpaque = true
        #if canImport(UIKit)
        if let uiImage = renderer.uiImage {
            return Image(uiImage: uiImage)
        }
        #endif
        return nil
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 20) {
            ShareCard(kind: .game(previewMatch))
            ShareCard(kind: .urgentGame(previewMatch))
            ShareCard(kind: .invite(referrerName: "Gabe"))
            ShareCard(kind: .becomeHost(referrerName: nil))
            ShareCard(kind: .recap(previewMatch))
        }
        .scaleEffect(0.3)
        .frame(height: ShareCard.size.height * 0.3 * 5)
    }
}

private let previewMatch: Match = {
    let start = Date().addingTimeInterval(3 * 3600)
    let facility = Facility(id: UUID(), name: "South Suburban Sports Dome", address: nil,
                            city: "Centennial", latitude: nil, longitude: nil, contactPhone: nil,
                            photoURL: nil, status: .active, entrancePhotoURL: nil, gateCode: nil,
                            parkingLatitude: nil, parkingLongitude: nil, parkingNote: nil)
    let slot = Slot(id: UUID(), facilityId: facility.id, startTime: start,
                    endTime: start.addingTimeInterval(5400), fieldSize: "6v6", basePrice: 0,
                    status: "open", facility: facility)
    let roster = (0..<9).map { _ in
        RosterEntry(playerId: UUID(), status: "confirmed", createdAt: Date(),
                    position: .midfield, note: nil, paymentDeadline: nil)
    }
    return Match(id: UUID(), slotId: slot.id, hostId: UUID(), skillLevel: "all", genderMix: "coed",
                 playerCap: 12, minPlayers: 8, description: nil, status: "open",
                 pricePerPlayerCents: 1_499, pricingSnapshotId: UUID(), pricingVersion: 1, slot: slot,
                 reservations: roster)
}()
