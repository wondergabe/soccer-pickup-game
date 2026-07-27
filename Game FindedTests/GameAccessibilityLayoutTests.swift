import SwiftUI
import Testing
@testable import Game_Finded

struct GameAccessibilityLayoutTests {
    @Test func interactiveTargetsMeetAppleMinimum() {
        #expect(GameAccessibilityLayout.minimumTapTarget >= 44)
    }

    @Test func accessibilityTextSizesUseExpandedLayouts() {
        #expect(!GameAccessibilityLayout.usesExpandedLayout(.xxxLarge))
        #expect(GameAccessibilityLayout.usesExpandedLayout(.accessibility1))
        #expect(GameAccessibilityLayout.usesExpandedLayout(.accessibility5))
    }
}
