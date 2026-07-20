//
//  BrandMark.swift
//  Game Finded
//
//  The kickr logo, drawn in SwiftUI so it stays crisp at any size and matches
//  the app icon exactly. The mark is a bold lowercase "k" with a soccer ball
//  as its period, tucked against the toe — "k●". `KickrMark` draws the k (+ ball);
//  `BrandMark` wraps it in the green→teal squircle; `BrandLockup` adds the wordmark.
//
//  Geometry is lifted verbatim from the brand assets' mark-mono.svg (120×120
//  space) so the SwiftUI mark and the shipped PNGs stay pixel-consistent.
//

import SwiftUI

/// The bare mark — the lowercase "k" and its soccer-ball period — authored in
/// the brand assets' native 120×120 space and scaled to fill whatever rect it's
/// drawn in, centered with a ~10% margin like the icon.
///
/// The ball is dropped below `ballThreshold` points, matching the brand guide's
/// rule to strip the ball detail at small sizes so it never turns to mush.
struct KickrMark: View {
    var foreground: Color = .white
    /// The ball's inner pentagon panel — set to the surface behind the mark.
    var panel: Color = Brand.primary
    var ballThreshold: CGFloat = 22

    // Canonical geometry, straight from the brand assets (mark-mono.svg, 120²).
    private static let strokes: [(CGPoint, CGPoint)] = [
        (CGPoint(x: 44, y: 30), CGPoint(x: 44, y: 90)),   // stem
        (CGPoint(x: 44, y: 66), CGPoint(x: 66, y: 45)),   // upper diagonal — the toe
        (CGPoint(x: 50, y: 62), CGPoint(x: 68, y: 90)),   // lower diagonal
    ]
    private static let ballCenter = CGPoint(x: 88, y: 75)
    private static let ballRadius: CGFloat = 10
    private static let pentagon = [
        CGPoint(x: 88, y: 68), CGPoint(x: 94, y: 72.5), CGPoint(x: 91.7, y: 80),
        CGPoint(x: 84.3, y: 80), CGPoint(x: 82, y: 72.5),
    ]
    private static let strokeWidth: CGFloat = 11

    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let showBall = side >= ballThreshold
            let r = Self.strokeWidth / 2

            // Combined bounding box (with the ball when shown) → centered at 80%.
            let minX = 44 - r
            let maxX = showBall ? max(68 + r, Self.ballCenter.x + Self.ballRadius) : 68 + r
            let minY = showBall ? min(30 - r, Self.ballCenter.y - Self.ballRadius) : 30 - r
            let maxY = 90 + r
            let bw = maxX - minX, bh = maxY - minY
            let scale = (0.80 * side) / max(bw, bh)
            let offX = (size.width - bw * scale) / 2 - minX * scale
            let offY = (size.height - bh * scale) / 2 - minY * scale
            func t(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale + offX, y: p.y * scale + offY) }

            var k = Path()
            for seg in Self.strokes { k.move(to: t(seg.0)); k.addLine(to: t(seg.1)) }
            ctx.stroke(k, with: .color(foreground),
                       style: StrokeStyle(lineWidth: Self.strokeWidth * scale, lineCap: .round, lineJoin: .round))

            if showBall {
                let c = t(Self.ballCenter), rr = Self.ballRadius * scale
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                         with: .color(foreground))
                var pent = Path()
                pent.move(to: t(Self.pentagon[0]))
                for p in Self.pentagon.dropFirst() { pent.addLine(to: t(p)) }
                pent.closeSubpath()
                ctx.fill(pent, with: .color(panel))
            }
        }
        .accessibilityLabel("kickr")
    }
}

/// The full app mark: white "k" + ball on the pitch-green squircle.
struct BrandMark: View {
    var size: CGFloat = 60

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(Brand.iconGradient)
            .frame(width: size, height: size)
            .overlay(
                KickrMark(foreground: .white, panel: Brand.primary)
                    .frame(width: size, height: size)
            )
            .accessibilityLabel("kickr")
    }
}

/// Horizontal lockup: mark + "kickr" wordmark, with an optional tagline.
struct BrandLockup: View {
    var markSize: CGFloat = 64
    var showTagline: Bool = true

    var body: some View {
        HStack(spacing: markSize * 0.28) {
            BrandMark(size: markSize)
            VStack(alignment: .leading, spacing: markSize * 0.12) {
                // Wordmark: Display 800, tracking −4.5%, lowercase (brand guide §06).
                let wordSize = markSize * 0.78
                Text("kickr")
                    .font(.system(size: wordSize, weight: .heavy))
                    .tracking(-wordSize * 0.045)
                    .foregroundStyle(.primary)
                if showTagline {
                    // Kicker/tagline: small uppercase green text on light → Deep Green.
                    Text("PICKUP SOCCER")
                        .font(.system(size: markSize * 0.16, weight: .semibold))
                        .tracking(markSize * 0.09)
                        .foregroundStyle(Brand.primaryDeep)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("kickr — pickup soccer")
    }
}

#Preview {
    VStack(spacing: 40) {
        BrandMark(size: 96)
        BrandLockup()
        HStack { BrandMark(size: 32); BrandMark(size: 20) }
    }
    .padding()
}
