import AppKit
import Foundation
import SwiftUI
import Testing
@testable import TooltipUI

/// What a tooltip says, where it goes, and how big it is.
@MainActor
struct TooltipTests {
    // MARK: What it says

    @Test func plainTextKeepsWhatMarkdownWouldStyle() {
        let tooltip = Tooltip("fix_the_*login*_bug", detail: "~/code/my_app")
        #expect(String(tooltip.title.characters) == "fix_the_*login*_bug")
        #expect(tooltip.title.runs.allSatisfy { $0.inlinePresentationIntent == nil })
        #expect(tooltip.detail.map { String($0.characters) } == "~/code/my_app")
    }

    @Test func markdownMakesWordsBold() throws {
        let tooltip = Tooltip(markdown: "Stage **all** files")
        #expect(String(tooltip.title.characters) == "Stage all files")
        let bold = tooltip.title.runs.filter { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true }
        let run = try #require(bold.first)
        #expect(bold.count == 1)
        #expect(String(tooltip.title[run.range].characters) == "all")
    }

    @Test func aHelpStringsFirstLineIsTheTitle() {
        let tooltip = Tooltip(lines: "agent/fix-login\n↓4 ↑1 · ~/agents/fix-login\nLocked")
        #expect(String(tooltip.title.characters) == "agent/fix-login")
        #expect(tooltip.detail.map { String($0.characters) } == "↓4 ↑1 · ~/agents/fix-login\nLocked")
        #expect(Tooltip(lines: "Fetch").detail == nil)
        #expect(Tooltip(lines: "Fetch\n").detail == nil)
    }

    @Test func voiceOverReadsTheShortcutAsHelpStringsWroteIt() {
        #expect(Tooltip("Stage All", shortcut: "⌘\u{2009}S").plainText == "Stage All (⌘\u{2009}S)")
        #expect(Tooltip("Stage All", shortcut: "⌘\u{2009}S", detail: "3 files").plainText == "Stage All (⌘\u{2009}S)\n3 files")
        #expect(Tooltip(lines: "main\n↓4 ↑1").plainText == "main\n↓4 ↑1")
        #expect(Tooltip(markdown: "Stage **all** files").plainText == "Stage all files")
    }

    // MARK: Where it goes

    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CGSize(width: 80, height: 24)
    private let button = CGRect(x: 100, y: 500, width: 40, height: 20)

    private func place(_ anchor: CGRect, _ edge: TooltipEdge = .bottom, _ alignment: TooltipAlignment = .start, on screen: CGRect? = nil) -> TooltipPlace {
        TooltipPlace(of: size, by: anchor, TooltipPlacement(edge: edge, alignment: alignment), on: screen ?? self.screen)
    }

    @Test func itGoesUnderTheViewLinedUpWithItsLeadingEdge() {
        // 6 points under the view, so that none of the view is covered.
        #expect(place(button) == TooltipPlace(frame: CGRect(x: 100, y: 470, width: 80, height: 24), edge: .bottom))
        #expect(place(button).frame.maxY == button.minY - TooltipMetrics.gap)
    }

    @Test func itCanBeCenteredOnTheView() {
        #expect(place(button, .bottom, .center).frame == CGRect(x: 80, y: 470, width: 80, height: 24))
        #expect(place(button, .top, .center).frame == CGRect(x: 80, y: 526, width: 80, height: 24))
    }

    @Test func itGoesOverOrBesideTheViewWhenAsked() {
        #expect(place(button, .top) == TooltipPlace(frame: CGRect(x: 100, y: 526, width: 80, height: 24), edge: .top))
        // Beside it, lined up with its top, or centered on it.
        #expect(place(button, .trailing) == TooltipPlace(frame: CGRect(x: 146, y: 496, width: 80, height: 24), edge: .trailing))
        #expect(place(button, .leading) == TooltipPlace(frame: CGRect(x: 14, y: 496, width: 80, height: 24), edge: .leading))
        #expect(place(button, .trailing, .center).frame == CGRect(x: 146, y: 498, width: 80, height: 24))
    }

    @Test func withoutRoomOnItsSideItGoesOnTheOpposite() {
        // At the bottom of the screen, as a button in the message box of a
        // window that fills it.
        let low = place(CGRect(x: 100, y: 10, width: 40, height: 20))
        #expect(low == TooltipPlace(frame: CGRect(x: 100, y: 36, width: 80, height: 24), edge: .top))
        let high = place(CGRect(x: 100, y: 770, width: 40, height: 20), .top)
        #expect(high == TooltipPlace(frame: CGRect(x: 100, y: 740, width: 80, height: 24), edge: .bottom))
        let right = place(CGRect(x: 950, y: 500, width: 40, height: 20), .trailing)
        #expect(right.edge == .leading)
        #expect(right.frame.maxX == 944)
        let left = place(CGRect(x: 10, y: 500, width: 40, height: 20), .leading)
        #expect(left.edge == .trailing)
        #expect(left.frame.minX == 56)
    }

    @Test func itStaysInsideTheScreensSides() {
        let right = place(CGRect(x: 960, y: 500, width: 20, height: 20))
        #expect(right.frame.maxX == 996)
        let left = place(CGRect(x: 0, y: 500, width: 20, height: 20), .bottom, .center)
        #expect(left.frame.minX == 4)
        // A screen left of the main one starts at a negative x.
        let other = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let edge = place(CGRect(x: -30, y: 500, width: 30, height: 20), on: other)
        #expect(edge.frame.maxX == -4)
    }

    @Test func withRoomOnNeitherSideItGoesWhereTheresMore() {
        let short = CGRect(x: 0, y: 0, width: 1000, height: 60)
        let low = place(CGRect(x: 100, y: 10, width: 40, height: 20), on: short)
        #expect(low.edge == .top)
        #expect(low.frame.maxY == 56)
    }

    // MARK: How big it is

    @Test func aShortTooltipIsAsWideAsItsWords() {
        let room = TooltipMetrics.shadowRoom * 2
        let fetch = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("Fetch"))).fittingSize
        #expect(fetch.width - room < 60)
        #expect(fetch.height - room > 20)
        #expect(fetch.height - room < 30)
    }

    @Test func aLongTooltipWrapsAtItsWidth() {
        let room = TooltipMetrics.shadowRoom * 2
        let padding = TooltipMetrics.padding.leading + TooltipMetrics.padding.trailing
        let one = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("Fetch"))).fittingSize
        let words = Array(repeating: "Pulls the branch's upstream and rebases onto it", count: 3).joined(separator: " ")
        let long = NSHostingView(rootView: TooltipCard(tooltip: Tooltip(words))).fittingSize
        #expect(long.width - room <= TooltipMetrics.textWidth + padding)
        #expect(long.width - room > TooltipMetrics.textWidth)
        // The words, without the padding and the room for the shadow, take
        // more than two lines.
        let around = room + TooltipMetrics.padding.top + TooltipMetrics.padding.bottom
        #expect(long.height - around > (one.height - around) * 2.5)
    }

    @Test func theShortcutStaysOnTheTitlesLine() {
        let title = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("Stage All"))).fittingSize
        let both = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("Stage All", shortcut: "⌘\u{2009}S"))).fittingSize
        #expect(both.height == title.height)
        #expect(both.width > title.width + 10)
    }

    @Test func detailLinesGoUnderTheTitle() {
        let title = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("main"))).fittingSize
        let two = NSHostingView(rootView: TooltipCard(tooltip: Tooltip(lines: "main\n↓4 ↑1 · ~/code/roga"))).fittingSize
        #expect(two.height > title.height + 12)
    }

    // MARK: How long it waits

    @Test func itWaitsUnlessOneWentAMomentAgo() {
        let timing = TooltipTiming.standard
        #expect(timing.wait(now: 100, lastHidden: nil) == timing.delay)
        #expect(timing.wait(now: 100, lastHidden: 99.7) == 0)
        #expect(timing.wait(now: 100, lastHidden: 99) == timing.delay)
    }
}

/// The window a tooltip shows in.
@MainActor
struct TooltipPanelTests {
    @Test func theWindowHoldsTheTooltipUnderTheView() {
        let presenter = TooltipPanelPresenter()
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let view = CGRect(x: 100, y: 500, width: 32, height: 32)
        let frame = presenter.windowFrame(for: Tooltip(lines: "Fetch from origin\nLast fetched 8 min ago"), by: view, .standard, on: screen)
        let card = frame.insetBy(dx: TooltipMetrics.shadowRoom, dy: TooltipMetrics.shadowRoom)
        // The tooltip starts 6 points under the view, at its leading edge,
        // and is as big as its words, which a hosting view that measures
        // nothing once made 16 points smaller than nothing.
        #expect(card.maxY == view.minY - TooltipMetrics.gap)
        #expect(card.minX == view.minX)
        #expect(card.width > 100)
        #expect(card.height > 35)
    }
}
