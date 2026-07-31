//
//  InteractivePopGestureTests.swift
//  Game FindedTests
//
//  Covers the policy half of the restored edge-swipe-back: the gesture may only
//  begin when the stack has somewhere to pop to. Starting it on the root is the
//  failure that wedges UINavigationController, so it's the part worth pinning.
//

import Testing
import UIKit
@testable import Game_Finded

@MainActor
struct InteractivePopGestureTests {
    private func makeDelegate(depth: Int) -> PopGestureDelegate {
        let nav = UINavigationController(rootViewController: UIViewController())
        for _ in 1..<max(depth, 1) {
            nav.pushViewController(UIViewController(), animated: false)
        }
        let delegate = PopGestureDelegate()
        delegate.navigationController = nav
        return delegate
    }

    @Test func doesNotBeginOnStackRoot() {
        #expect(makeDelegate(depth: 1).canPop == false)
    }

    @Test func beginsOnAPushedScreen() {
        #expect(makeDelegate(depth: 2).canPop == true)
    }

    @Test func beginsDeeperInTheStack() {
        #expect(makeDelegate(depth: 4).canPop == true)
    }

    @Test func doesNotBeginWithoutANavigationController() {
        #expect(PopGestureDelegate().canPop == false)
    }

    @Test func doesNotTreatNavigatingDeeperAsACompletedPop() {
        let root = UIViewController()
        let detail = UIViewController()
        let deeperScreen = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.pushViewController(detail, animated: false)
        nav.pushViewController(deeperScreen, animated: false)

        #expect(PopGestureHost.didPop(detail, from: nav) == false)
    }

    @Test func recognizesACompletedPopAfterTheScreenLeavesTheStack() {
        let root = UIViewController()
        let detail = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.pushViewController(detail, animated: false)
        nav.popViewController(animated: false)

        #expect(PopGestureHost.didPop(detail, from: nav))
    }
}
