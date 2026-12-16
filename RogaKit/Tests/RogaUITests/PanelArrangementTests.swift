import SwiftUI
import Testing
@testable import RogaUI

/// Where the files and the diff go, and how the room is shared while they're
/// beside history.
@Suite
struct PanelArrangementTests {
    @Test func theyGoBesideHistoryOnceBothHaveTheirNarrowest() {
        #expect(!PanelArrangement.fitsBeside(width: 676))
        #expect(PanelArrangement.fitsBeside(width: 677))
    }

    @Test func theDefaultWindowHasThemBesideHistory() {
        // With the sidebar at its usual width, and the line after it.
        let middle = WindowSize.preferred.width - SidebarWidth.ideal - 1
        #expect(PanelArrangement.fitsBeside(width: middle))
    }

    @Test func historyTakesAShareUntilItsDraggedAndNoMoreThanItNeeds() {
        #expect(PanelArrangement.historyWidth(0, in: 1000) == 430)
        #expect(PanelArrangement.historyWidth(0, in: 2000) == 500)
        #expect(PanelArrangement.historyWidth(0, in: 677) == 320)
    }

    @Test func draggingHistoryLeavesEachItsNarrowest() {
        #expect(PanelArrangement.historyWidth(600, in: 1000) == 600)
        #expect(PanelArrangement.historyWidth(900, in: 1000) == 643)
        #expect(PanelArrangement.historyWidth(1, in: 1000) == 320)
    }

    @Test func blameNeedsMoreRoomBesideHistoryAndKeepsIt() {
        let blame = PanelArrangement.minimumBlameWidth
        #expect(!PanelArrangement.fitsBeside(width: 960, review: blame))
        #expect(PanelArrangement.fitsBeside(width: 961, review: blame))
        #expect(PanelArrangement.historyWidth(0, in: 961, review: blame) == 320)
        #expect(PanelArrangement.historyWidth(600, in: 1200, review: blame) == 559)
    }

    @Test func panelsBesideHistoryAreNeverMinimized() {
        var size = LowerPanelSize.minimized
        let binding = Binding { size } set: { size = $0 }.withoutMinimized
        #expect(binding.wrappedValue == .regular)
        binding.wrappedValue = .maximized
        #expect(size == .maximized)
        binding.wrappedValue = .minimized
        #expect(size == .regular)
    }
}
