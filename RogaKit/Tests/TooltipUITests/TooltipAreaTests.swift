import AppKit
import Foundation
import Testing
@testable import TooltipUI

/// Tooltips for the parts an AppKit view draws, followed as the pointer
/// moves over them.
@MainActor
struct TooltipAreaTests {
    private let runtime = ManualRuntime()
    private let presenter = RecordingPresenter()
    private let window: NSWindow
    private let view: NSView

    init() {
        // A window that's never shown, so nothing comes on the screen.
        window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 300, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        window.contentView = view
    }

    private func area() -> TooltipArea {
        let area = TooltipArea(on: view) { point in
            // Two badges, side by side.
            if NSRect(x: 10, y: 40, width: 50, height: 20).contains(point) {
                return TooltipPart(id: "main", rect: NSRect(x: 10, y: 40, width: 50, height: 20), tooltip: Tooltip("main"))
            }
            if NSRect(x: 70, y: 40, width: 80, height: 20).contains(point) {
                return TooltipPart(id: "origin", rect: NSRect(x: 70, y: 40, width: 80, height: 20), tooltip: Tooltip("origin/main"))
            }
            return nil
        }
        area.controller = TooltipController(presenter: presenter, runtime: runtime)
        return area
    }

    private func move(_ area: TooltipArea, to point: NSPoint) {
        let event = NSEvent.mouseEvent(with: .mouseMoved, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        area.mouseMoved(with: event)
    }

    @Test func eachPartHasItsOwnTooltip() {
        let area = area()
        move(area, to: NSPoint(x: 20, y: 50))
        runtime.advance(by: 0.5)
        #expect(presenter.showing == "main")
        move(area, to: NSPoint(x: 30, y: 50))
        #expect(presenter.shows.count == 1)
        move(area, to: NSPoint(x: 100, y: 50))
        #expect(presenter.showing == "origin/main")
        // Between the parts, there's nothing to explain.
        move(area, to: NSPoint(x: 200, y: 50))
        #expect(presenter.showing == nil)
    }

    @Test func itHangsFromThePartOnTheScreen() throws {
        let area = area()
        move(area, to: NSPoint(x: 100, y: 50))
        runtime.advance(by: 0.5)
        let anchor = try #require(area.controller.shown?.anchor())
        #expect(anchor.rect == NSRect(x: 270, y: 340, width: 80, height: 20))
        #expect(anchor.window === window)
    }

    @Test func leavingTheViewTakesItAway() {
        let area = area()
        move(area, to: NSPoint(x: 20, y: 50))
        runtime.advance(by: 0.5)
        let event = NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        area.mouseExited(with: event)
        #expect(presenter.showing == nil)
    }

    @Test func removingItStopsTrackingAndTakesItAway() {
        let area = area()
        #expect(view.trackingAreas.count == 1)
        move(area, to: NSPoint(x: 20, y: 50))
        runtime.advance(by: 0.5)
        area.remove()
        #expect(view.trackingAreas.isEmpty)
        #expect(presenter.showing == nil)
    }

    @Test func aWholeViewTooltipReadsItsWordsWhenThePointerArrives() {
        var words = "Unstage Hunk"
        let area = TooltipArea(on: view) { Tooltip(words) }
        area.controller = TooltipController(presenter: presenter, runtime: runtime)
        words = "Stage Hunk"
        move(area, to: NSPoint(x: 150, y: 10))
        runtime.advance(by: 0.5)
        #expect(presenter.showing == "Stage Hunk")
    }
}
