//
//  Haptics.swift
//  Game Finded
//
//  Tiny wrapper around the system feedback generators so views/view models can
//  fire consistent haptics with one call.
//

import UIKit
import CoreHaptics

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

/// Custom CoreHaptics patterns for the app's signature moments. Falls back to the
/// standard success buzz on devices without a haptic engine (incl. the Simulator).
final class HapticEngine {
    static let shared = HapticEngine()

    private var engine: CHHapticEngine?
    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() { prepare() }

    private func prepare() {
        guard supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.resetHandler = { [weak self] in try? self?.engine?.start() }
        try? engine?.start()
    }

    /// "You're in" — a confident double-tap that settles into a soft swell.
    func playJoin() {
        let events: [CHHapticEvent] = [
            transient(time: 0, intensity: 0.7, sharpness: 0.6),
            transient(time: 0.11, intensity: 1.0, sharpness: 0.85),
            continuous(time: 0.15, duration: 0.22, intensity: 0.45, sharpness: 0.3)
        ]
        play(events) { Haptics.success() }
    }

    /// "Game is on!" — a rising triple-burst finishing with a swell.
    func playCelebration() {
        var events: [CHHapticEvent] = (0..<3).map { i in
            transient(time: Double(i) * 0.1,
                      intensity: 0.6 + Float(i) * 0.15,
                      sharpness: 0.5 + Float(i) * 0.15)
        }
        events.append(continuous(time: 0.32, duration: 0.4, intensity: 0.85, sharpness: 0.5))
        play(events) { Haptics.success() }
    }

    // MARK: - Helpers

    private func transient(time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: time)
    }

    private func continuous(time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: time, duration: duration)
    }

    private func play(_ events: [CHHapticEvent], fallback: () -> Void) {
        guard supportsHaptics, let engine else { fallback(); return }
        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            fallback()
        }
    }
}
