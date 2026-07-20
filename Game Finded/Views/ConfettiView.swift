//
//  ConfettiView.swift
//  Game Finded
//
//  A lightweight, dependency-free confetti burst used for celebratory moments
//  (e.g. a game reaching its minimum player count). Self-dismisses via `onComplete`.
//

import SwiftUI

struct ConfettiView: View {
    var onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pieceCount = 45
    private let colors: [Color] = [Brand.primary, .orange, .yellow, .pink, .blue, .mint]

    var body: some View {
        Group {
            // Reduce Motion → render nothing and complete promptly, so the moment's
            // haptic still fires without any flying confetti.
            if reduceMotion {
                Color.clear
            } else {
                GeometryReader { geo in
                    ZStack {
                        ForEach(0..<pieceCount, id: \.self) { index in
                            ConfettiPiece(
                                color: colors[index % colors.count],
                                startX: .random(in: 0...geo.size.width),
                                endX: .random(in: 0...geo.size.width),
                                fall: geo.size.height + 60,
                                delay: .random(in: 0...0.25),
                                spin: .random(in: 1.5...4)
                            )
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .task {
            let nanos: UInt64 = reduceMotion ? 200_000_000 : 1_700_000_000
            try? await Task.sleep(nanoseconds: nanos)
            onComplete()
        }
    }
}

private struct ConfettiPiece: View {
    let color: Color
    let startX: CGFloat
    let endX: CGFloat
    let fall: CGFloat
    let delay: Double
    let spin: Double

    @State private var animating = false

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: 8, height: 12)
            .rotationEffect(.degrees(animating ? spin * 360 : 0))
            .position(x: animating ? endX : startX, y: animating ? fall : -40)
            .opacity(animating ? 0 : 1)
            .onAppear {
                withAnimation(.easeIn(duration: 1.5).delay(delay)) {
                    animating = true
                }
            }
    }
}
