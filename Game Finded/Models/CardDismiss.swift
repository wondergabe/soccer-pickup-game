//
//  CardDismiss.swift
//  Game Finded
//
//  Pure, view-agnostic math for swipe-to-dismiss on a floating card — today the
//  Nearby map's game preview. Keeps three decisions out of the view and under
//  test: how far the card follows the finger (1:1 down, rubber-banded up), how
//  much it fades on the way out, and whether releasing should dismiss or snap
//  back. The release rule projects the finger's velocity forward, so a short flick
//  dismisses and a drag yanked back up at the last moment stays put — a plain
//  distance threshold gets both of those wrong. Side-effect-free and unit-tested.
//

import CoreGraphics

enum CardDismiss {

    // MARK: - Tuning

    /// Downward travel that dismisses on its own, with no flick behind it.
    static let dismissDistance: CGFloat = 80

    /// How far ahead release velocity is projected, in seconds. Roughly a sixth of
    /// a second is where a flick starts reading as intent rather than overshoot.
    static let velocityProjection: CGFloat = 0.16

    /// Furthest the card can travel *up*, however hard it's pulled. The card
    /// already sits at the bottom of the screen, so upward drag isn't a gesture —
    /// it only needs to feel alive instead of nailed down.
    static let upwardLimit: CGFloat = 90

    /// How fast upward resistance builds. Lower is stiffer.
    static let upwardResistance: CGFloat = 0.55

    /// Opacity the card has given up by the time it reaches the dismiss threshold.
    static let fadeAtThreshold: CGFloat = 0.35

    // MARK: - Geometry

    /// Vertical offset to render for a raw drag translation. Downward drags track
    /// the finger exactly; upward drags rubber-band toward `upwardLimit` and never
    /// quite reach it.
    static func offset(for translation: CGFloat) -> CGFloat {
        guard translation < 0 else { return translation }
        return -rubberBand(-translation)
    }

    /// Asymptotic resistance curve — maps any distance into `0..<upwardLimit`,
    /// softening the further it's pulled.
    private static func rubberBand(_ distance: CGFloat) -> CGFloat {
        (1 - 1 / (distance * upwardResistance / upwardLimit + 1)) * upwardLimit
    }

    /// 0…1 progress toward dismissal. Upward drag reads as no progress at all.
    static func progress(for translation: CGFloat) -> CGFloat {
        min(max(translation, 0) / dismissDistance, 1)
    }

    /// Card opacity mid-drag, so it visibly lets go rather than snapping out.
    static func opacity(for translation: CGFloat) -> CGFloat {
        1 - progress(for: translation) * fadeAtThreshold
    }

    // MARK: - Release

    /// Whether releasing here should dismiss. Distance and velocity are summed
    /// rather than or-ed: a fast flick clears the threshold early, and a drag
    /// travelling back upward on release falls short of it again.
    static func shouldDismiss(translation: CGFloat, velocity: CGFloat) -> Bool {
        translation + velocity * velocityProjection > dismissDistance
    }
}
