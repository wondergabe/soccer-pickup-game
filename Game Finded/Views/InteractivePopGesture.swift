//
//  InteractivePopGesture.swift
//  Game Finded
//
//  Gives back the edge-swipe-to-go-back gesture on screens that hide the
//  navigation bar to run their own chrome.
//
//  UIKit wires `interactivePopGestureRecognizer` to the system back button, so
//  `.navigationBarBackButtonHidden(true)` silently takes the swipe with it — the
//  gesture people expect on every pushed screen in iOS. Dropping a zero-size
//  representable into the hierarchy lets us reach the enclosing
//  `UINavigationController` and re-arm it while keeping the custom hero controls.
//

import SwiftUI
import UIKit

// MARK: - Modifier

extension View {
    /// Restores the system edge-swipe-back on a screen that hides the navigation
    /// bar (and with it, the back button UIKit ties the gesture to).
    ///
    /// Pair this with `.navigationBarBackButtonHidden(true)` — on its own it is a
    /// no-op, since the gesture is already live when the back button is showing.
    func interactivePopGestureEnabled() -> some View {
        background {
            InteractivePopGestureEnabler()
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Bridge

private struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopGestureHost { PopGestureHost() }
    func updateUIViewController(_ uiViewController: PopGestureHost, context: Context) {}
}

/// An invisible child controller that re-arms the pop gesture whenever its screen
/// is on top, and puts the navigation controller back the way it found it on the
/// way out so no other screen inherits our delegate.
final class PopGestureHost: UIViewController {
    private let popDelegate = PopGestureDelegate()
    private weak var armedGesture: UIGestureRecognizer?
    private var originalDelegate: UIGestureRecognizerDelegate?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        arm()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        disarm()
    }

    private func arm() {
        guard let navigationController,
              let gesture = navigationController.interactivePopGestureRecognizer,
              armedGesture == nil else { return }

        originalDelegate = gesture.delegate
        popDelegate.navigationController = navigationController
        gesture.delegate = popDelegate
        gesture.isEnabled = true
        armedGesture = gesture
    }

    private func disarm() {
        // Only fires on a completed transition — an interactive swipe the user
        // cancels never reaches `viewDidDisappear`, so the gesture stays armed.
        guard let gesture = armedGesture else { return }
        gesture.delegate = originalDelegate
        armedGesture = nil
        originalDelegate = nil
    }
}

// MARK: - Gesture policy

/// Stands in for UIKit's own pop-gesture delegate while a bar-hiding screen is up.
final class PopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var navigationController: UINavigationController?

    /// Only begin when there is a screen to go back to. Letting the swipe start on
    /// the stack's root is what leaves `UINavigationController` wedged and
    /// ignoring every subsequent push.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        canPop
    }

    /// The detail page is a `ScrollView` sitting over a map. The edge swipe owns
    /// the drag alone so a horizontal pull never scrolls and pops at once.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    /// Exposed for tests: whether the stack has somewhere to pop back to.
    var canPop: Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }
}
