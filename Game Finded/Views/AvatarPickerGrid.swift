//
//  AvatarPickerGrid.swift
//  Game Finded
//
//  The curated avatar chooser, shown wherever a player used to pick a photo:
//  first-run onboarding and Profile → Edit. Pure input — it owns no I/O and reports
//  the chosen slug through a binding, the same contract the *Sheet screens follow.
//
//  The first tile is the player's own initials, which is what `nil` renders as. It's
//  spelled out as a real choice rather than left as the fallback you land on by not
//  choosing: plenty of players would rather be their own initials than a soccer ball,
//  and an invisible default reads as "you have to pick one of these".
//
//  Tapping is one of the small delight moments, so selection carries the standard
//  chip haptic plus a spring on the ring, matching ChoiceGrid next door.
//

import SwiftUI

struct AvatarPickerGrid: View {
    /// The player's name, used to render the initials tile.
    let name: String
    /// The chosen `PresetAvatar` slug, or nil for initials.
    @Binding var selection: String?
    var size: CGFloat = 62

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: size + 14), spacing: 14)]
    }

    private var initialsName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "?" : trimmed
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 14) {
            Button { selection = nil } label: {
                ring(selected: selection == nil, tint: Brand.secondary) {
                    InitialsAvatar(name: initialsName, size: size)
                }
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityLabel("Your initials")
            .accessibilityAddTraits(selection == nil ? [.isSelected] : [])

            ForEach(PresetAvatar.all) { avatar in
                Button { selection = avatar.slug } label: {
                    ring(selected: selection == avatar.slug, tint: Color(hex: avatar.hex)) {
                        Image(avatar.assetName)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size, height: size)
                            .clipShape(Circle())
                    }
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityLabel(avatar.label)
                .accessibilityAddTraits(selection == avatar.slug ? [.isSelected] : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    // MARK: - Selection ring

    /// The ring picks up each tile's own hue so the chrome never fights the art.
    private func ring<Content: View>(
        selected: Bool,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .frame(width: size, height: size)
            .overlay(
                Circle().stroke(tint, lineWidth: selected ? 3 : 0).padding(-4)
            )
            .scaleEffect(selected ? 1.06 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: selected)
            .padding(4)
    }
}
