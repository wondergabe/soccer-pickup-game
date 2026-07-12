//
//  Haptics.swift
//  Game Finded
//
//  Tiny wrapper around the system feedback generators so views/view models can
//  fire consistent haptics with one call.
//

import UIKit

enum Haptics {
    /// A confirming "it worked" tap — e.g. joined a game.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// A soft "something went wrong" buzz.
    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// A light selection tap — e.g. leaving a game.
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
