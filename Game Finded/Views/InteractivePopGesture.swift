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
    private let completionFeedback = UIImpactFeedbackGenerator(style: .light)
    private weak var armedGesture: UIGestureRecognizer?
    private weak var armedNavigationController: UINavigationController?
    private weak var armedScreen: UIViewController?
    private var originalDelegate: UIGestureRecognizerDelegate?
    private var isInteractiveTransition = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isInteractiveTransition = false
        arm()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isInteractiveTransition =
            armedNavigationController?.transitionCoordinator?.isInteractive == true
        if isInteractiveTransition {
            completionFeedback.prepare()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        let completedInteractivePop: Bool
        if isInteractiveTransition,
           let navigationController = armedNavigationController,
           let screen = armedScreen {
            completedInteractivePop = Self.didPop(screen, from: navigationController)
        } else {
            completedInteractivePop = false
        }
        disarm()
        if completedInteractivePop {
            completionFeedback.impactOccurred(intensity: 0.7)
        }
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
        armedNavigationController = navigationController
        armedScreen = navigationController.topViewController
    }

    private func disarm() {
        // Only fires on a completed transition — an interactive swipe the user
        // cancels never reaches `viewDidDisappear`, so the gesture stays armed.
        guard let gesture = armedGesture else { return }
        gesture.delegate = originalDelegate
        armedGesture = nil
        armedNavigationController = nil
        armedScreen = nil
        originalDelegate = nil
        popDelegate.navigationController = nil
        isInteractiveTransition = false
    }

    /// A push makes this host disappear too, so disappearance alone is not proof
    /// that the detail was popped. A completed pop is the case where the screen
    /// that armed the gesture no longer exists in the navigation stack.
    static func didPop(
        _ screen: UIViewController,
        from navigationController: UINavigationController
    ) -> Bool {
        !navigationController.viewControllers.contains { $0 === screen }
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
