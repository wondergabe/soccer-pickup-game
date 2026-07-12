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

// MARK: - Avatars

/// A colorful circle with a person's initials — deterministic color per name.
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 36

    private var initials: String {
        let letters = name
            .split(separator: " ")
            .prefix(2)
            .compactMap(\.first)
        let result = String(letters).uppercased()
        return result.isEmpty ? "?" : result
    }

    private var color: Color {
        let hash = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return Color(hue: Double(hash % 360) / 360.0, saturation: 0.55, brightness: 0.72)
    }

    var body: some View {
        Circle()
            .fill(color.gradient)
            .frame(width: size, height: size)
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
    let names: [UUID: String]
    var maxShown = 4
    var size: CGFloat = 28

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(ids.prefix(maxShown)), id: \.self) { id in
                InitialsAvatar(name: names[id] ?? "?", size: size)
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
