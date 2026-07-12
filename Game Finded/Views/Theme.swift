//
//  Theme.swift
//  Game Finded
//
//  Shared design system: brand colors, card styling, chips, and initials avatars.
//  Keeping these in one place is what makes the app feel consistent end to end.
//

import SwiftUI

enum Brand {
    /// Pitch green — the app's primary accent.
    static let primary = Color(red: 0.11, green: 0.66, blue: 0.38)
    static let cornerRadius: CGFloat = 18
}

// MARK: - Card container

private struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Brand.cornerRadius))
    }
}

extension View {
    /// Wraps content in the standard padded, rounded card surface.
    func card() -> some View { modifier(CardBackground()) }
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
        .background(Capsule().fill(active ? Brand.primary.opacity(0.18) : Color(.secondarySystemFill)))
        .foregroundStyle(active ? Brand.primary : .primary)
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
            if let imageURL, let url = URL(string: imageURL) {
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
                InitialsAvatar(name: players[id]?.displayName ?? "?", imageURL: players[id]?.avatarURL, size: size)
                    .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 2))
            }
            if ids.count > maxShown {
                Text("+\(ids.count - maxShown)")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
                    .background(Color(.tertiarySystemFill), in: Circle())
                    .overlay(Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 2))
            }
        }
    }
}
