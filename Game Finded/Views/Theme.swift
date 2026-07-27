//
//  Theme.swift
//  Game Finded
//
//  Shared design system: brand colors, card styling, chips, and initials avatars.
//  Keeping these in one place is what makes the app feel consistent end to end.
//

import SwiftUI

extension Color {
    /// Builds an opaque sRGB color from a `#RRGGBB` hex string — used to pin the
    /// brand palette to the exact values in the kickr brand guide.
    init(hex: String) {
        let raw = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = UInt64(raw, radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }
}

/// The kickr brand palette, straight from the brand guide (§05 Color). One place
/// so the app tracks a single, on-brand set of values end to end.
enum Brand {

    // MARK: Greens

    /// Pitch Green (#1CA861) — the brand core: icon, accents, primary buttons.
    /// Sourced from the `PitchGreen` asset so code and catalog never drift.
    static let primary = Color("PitchGreen")
    /// Deep Green (#178A50) — pressed states and small green text on light.
    static let primaryDeep = Color(hex: "#178A50")
    /// Icon-gradient light stop (#22C06E). Reserved for the app icon / mark.
    static let greenLite = Color(hex: "#22C06E")
    /// Icon-gradient dark stop (#0E9E86). Reserved for the app icon / mark.
    static let teal = Color(hex: "#0E9E86")
    /// The 135° green→teal gradient used on the app icon and the in-app mark.
    static let iconGradient = LinearGradient(
        colors: [greenLite, teal], startPoint: .topLeading, endPoint: .bottomTrailing)

    // MARK: Neutrals

    /// Ink (#0B0B0C) — primary text.
    static let ink = Color(hex: "#0B0B0C")
    /// Secondary grey (#8A8A8E) — metadata and captions.
    static let secondary = Color(hex: "#8A8A8E")
    /// Ground (#F2F2F7) — the brand guide's neutral background token.
    static let ground = Color(hex: "#F2F2F7")
    /// Warm beige page background that lets white cards float above it (#F5F0E3).
    static let background = Color(hex: "#F5F0E3")
    /// Surface (#FFFFFF) — cards and tiles.
    static let card = Color.white
    /// Hairline (#E6E6EB) — dividers and separators.
    static let line = Color(hex: "#E6E6EB")

    // MARK: Functional — status only

    /// Assists / info (#2E7DF6).
    static let assists = Color(hex: "#2E7DF6")
    /// Games / activity (#FF7A3D).
    static let games = Color(hex: "#FF7A3D")
    /// Warning (#FF9500).
    static let warning = Color(hex: "#FF9500")
    /// Destructive (#FF3B30).
    static let destructive = Color(hex: "#FF3B30")

    /// Dead-inventory amber (#E8A13A) — warm tint for unsold, recoverable operator
    /// hours in the utilization heatmap. Semantic: "money left on the table".
    static let deadInventory = Color(hex: "#E8A13A")

    /// Softer squircle corner used across cards and tiles.
    static let cornerRadius: CGFloat = 22
}

// MARK: - Motion

/// Shared animation + transition constants so every screen springs/settles with the
/// same feel. Use `.brandAnimation(...)` / `.brandTransition(...)` so Reduce Motion
/// is honored automatically (large springs collapse to no animation there).
enum Motion {
    /// The signature content spring (cards settling, rosters updating, hero pops).
    static let spring = Animation.spring(response: 0.4, dampingFraction: 0.82)
    /// A slightly softer spring for step-to-step flow transitions (onboarding).
    static let gentleSpring = Animation.spring(response: 0.45, dampingFraction: 0.85)
    /// A quick settle for small state flips (chips, toggles, counts).
    static let snappy = Animation.snappy(duration: 0.18)

    /// Scale + fade for cards/heroes appearing.
    static let cardTransition = AnyTransition.scale(scale: 0.96).combined(with: .opacity)
    /// Left/right slide + fade for stepping forward/back through a flow.
    static let slide = AnyTransition.asymmetric(
        insertion: .move(edge: .trailing).combined(with: .opacity),
        removal: .move(edge: .leading).combined(with: .opacity)
    )
}

private struct BrandAnimation<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    let value: V
    func body(content: Content) -> some View {
        // Reduce Motion → snap instantly (no large springs), everything else intact.
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

private struct BrandTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let transition: AnyTransition
    func body(content: Content) -> some View {
        // Reduce Motion → a plain opacity fade instead of scale/slide.
        content.transition(reduceMotion ? .opacity : transition)
    }
}

extension View {
    /// Animates `value` changes with a brand animation, disabled under Reduce Motion.
    func brandAnimation<V: Equatable>(_ animation: Animation? = Motion.spring, value: V) -> some View {
        modifier(BrandAnimation(animation: animation, value: value))
    }

    /// Applies a brand transition that degrades to a fade under Reduce Motion.
    func brandTransition(_ transition: AnyTransition = Motion.cardTransition) -> some View {
        modifier(BrandTransition(transition: transition))
    }
}

// MARK: - Card container

/// The soft, layered shadow that lifts every card off the grouped background —
/// a hairline contact shadow plus a wide ambient one, matching the redesign.
private struct SoftCardShadow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.06), radius: 3, x: 0, y: 1)
            .shadow(color: .black.opacity(0.10), radius: 18, x: 0, y: 10)
    }
}

extension View {
    /// Applies the standard soft card shadow to a shape or surface.
    func softCardShadow() -> some View { modifier(SoftCardShadow()) }
}

private struct CardBackground: ViewModifier {
    var cornerRadius: CGFloat = Brand.cornerRadius
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Brand.card)
                    .softCardShadow()
            )
    }
}

extension View {
    /// Wraps content in the standard padded, rounded card surface.
    func card(cornerRadius: CGFloat = Brand.cornerRadius) -> some View {
        modifier(CardBackground(cornerRadius: cornerRadius))
    }
}

// MARK: - Chip

struct TagChip: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.16), in: Capsule())
        .foregroundStyle(tint == .secondary ? Color.primary : tint)
    }
}

// MARK: - Accessible game layout

enum GameAccessibilityLayout {
    static let minimumTapTarget: CGFloat = 44

    static func usesExpandedLayout(_ size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize
    }
}

/// Intrinsic-width rows that wrap instead of clipping when Dynamic Type enlarges
/// game metadata chips. Unlike a horizontal scroller, every value remains visible
/// to sighted users and VoiceOver in the card's normal reading order.
struct WrappingHStack: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(subviews: subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(subviews: subviews, width: bounds.width)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func layout(subviews: Subviews, width: CGFloat) -> (size: CGSize, points: [CGPoint]) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, max(0, x - spacing))
        }

        let resolvedWidth = width.isFinite ? min(width, widest) : widest
        return (CGSize(width: resolvedWidth, height: y + lineHeight), points)
    }
}

// MARK: - Button style

/// Subtle press-scale for tappable cards (also keeps the label's own colors).
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - Filter chip

struct FilterChip: View {
    let title: String
    var active = false
    var showsChevron = true

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            if showsChevron { Image(systemName: "chevron.down").font(.caption2.bold()) }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 44)
        .background(Capsule().fill(active ? Brand.primary.opacity(0.18) : Color(.secondarySystemFill)))
        .foregroundStyle(active ? Brand.primary : .primary)
    }
}

// MARK: - Match urgency tint

extension MatchUrgency {
    /// The feed/map accent for this urgency: warm for "act now", brand green for the
    /// encouraging middle, muted grey when there's room (or the game is simply full).
    /// One mapping so the card, the map pins, and the pick-a-time list never drift.
    var tint: Color {
        switch level {
        case .critical: Brand.games              // warm orange — last spot / almost gone
        case .notice:   self == .full ? .secondary : Brand.primary
        case .calm:     .secondary
        }
    }
}

// MARK: - Pulsing accent glow

/// A slow, breathing glow used to draw the eye to a primary call-to-action
/// (e.g. the Join button). Disable it once the action no longer applies so a
/// static button doesn't keep pulsing.
private struct PulsingGlow: ViewModifier {
    var color: Color
    var active: Bool
    @State private var swell = false

    func body(content: Content) -> some View {
        content
            .shadow(color: color.opacity(active ? (swell ? 0.55 : 0.32) : 0),
                    radius: active ? (swell ? 22 : 12) : 0,
                    x: 0, y: active ? 10 : 0)
            .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: swell)
            .onAppear { if active { swell = true } }
            .onChange(of: active) { _, isActive in swell = isActive }
    }
}

extension View {
    /// Wraps a filled control in a breathing accent glow while `active`.
    func pulsingGlow(_ color: Color = Brand.primary, active: Bool = true) -> some View {
        modifier(PulsingGlow(color: color, active: active))
    }
}

// MARK: - Live sync pulse

/// A small dot that gently breathes — a "live / synced now" indicator.
struct PulsingDot: View {
    var color: Color = Brand.primary
    var size: CGFloat = 8
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(pulse ? 0.6 : 1)
            .opacity(pulse ? 0.35 : 1)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
    }
}

// MARK: - Skeleton loading

/// A gentle opacity pulse for placeholder content.
private struct Shimmer: ViewModifier {
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.45 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: dim)
            .onAppear { dim = true }
    }
}

extension View {
    func shimmering() -> some View { modifier(Shimmer()) }
}

/// A placeholder card shown while the feed loads.
struct SkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                RoundedRectangle(cornerRadius: 6).frame(width: 150, height: 16)
                Spacer()
                RoundedRectangle(cornerRadius: 6).frame(width: 48, height: 14)
            }
            HStack(spacing: 6) {
                Capsule().frame(width: 54, height: 22)
                Capsule().frame(width: 70, height: 22)
                Capsule().frame(width: 60, height: 22)
            }
            HStack {
                RoundedRectangle(cornerRadius: 14).frame(width: 96, height: 28)
                Spacer()
                RoundedRectangle(cornerRadius: 6).frame(width: 44, height: 16)
            }
        }
        .foregroundStyle(.quaternary)
        .card()
    }
}

// MARK: - Avatars

/// A person's avatar: their uploaded photo if present, else a colorful circle
/// with their initials (deterministic color per name).
struct InitialsAvatar: View {
    let name: String
    var imageURL: String?
    /// Chosen `PresetAvatar` slug. Resolution order is preset → legacy uploaded photo
    /// → initials: players now pick from the catalog, but profiles from before that
    /// still carry an uploaded image and must keep rendering it.
    var preset: String?
    var size: CGFloat = 36

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }

    private var color: Color {
        let hash = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Color(hue: Double(hash % 360) / 360.0, saturation: 0.55, brightness: 0.72)
    }

    var body: some View {
        Group {
            if let avatar = PresetAvatar.resolve(preset) {
                Image(avatar.assetName).resizable().aspectRatio(contentMode: .fill)
            } else if let imageURL, let url = URL(string: imageURL) {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    initialsCircle
                }
            } else {
                initialsCircle
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var initialsCircle: some View {
        Circle()
            .fill(color.gradient)
            .overlay(
                Text(initials)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}

/// Overlapping avatars with a "+N" overflow bubble.
struct AvatarStack: View {
    let ids: [UUID]
    let players: [UUID: PlayerProfile]
    var maxShown = 4
    var size: CGFloat = 28

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(ids.prefix(maxShown)), id: \.self) { id in
                InitialsAvatar(name: players[id]?.displayName ?? "?",
                               imageURL: players[id]?.avatarURL,
                               preset: players[id]?.avatarPreset,
                               size: size)
                    .overlay(Circle().stroke(Brand.card, lineWidth: 2))
            }
            if ids.count > maxShown {
                Text("+\(ids.count - maxShown)")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(Color(.tertiarySystemFill), in: Circle())
                    .overlay(Circle().stroke(Brand.card, lineWidth: 2))
            }
        }
    }
}
