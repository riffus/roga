import AppKit
import Foundation
import Testing
@testable import TooltipUI

/// When tooltips show and go: the wait, moving from one view to the next,
/// and what takes them away.
@MainActor
struct TooltipControllerTests {
    private let runtime = ManualRuntime()
    private let presenter = RecordingPresenter()
    private let controller: TooltipController
    private let fetch: AnyHashable = "fetch"
    private let pull: AnyHashable = "pull"

    init() {
        controller = TooltipController(presenter: presenter, runtime: runtime)
    }

    private func request(_ owner: AnyHashable, _ words: String, part: Int? = nil) -> TooltipController.Request {
        TooltipController.Request(
            owner: owner,
            part: part,
            placement: .standard,
            anchor: { TooltipAnchor(rect: CGRect(x: 100, y: 100, width: 40, height: 20), window: nil) },
            tooltip: { Tooltip(words) }
        )
    }

    @Test func theFirstTooltipWaits() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.39)
        #expect(presenter.showing == nil)
        runtime.advance(by: 0.02)
        #expect(presenter.showing == "Fetch")
        #expect(presenter.shows.last?.fades == true)
    }

    @Test func leavingBeforeTheWaitShowsNothing() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.2)
        controller.leave(fetch)
        runtime.advance(by: 1)
        #expect(presenter.shows.isEmpty)
        #expect(runtime.watches == 0)
    }

    @Test func theNextViewsTooltipShowsAtOnceWhileOneShows() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        controller.hover(request(pull, "Pull"))
        #expect(presenter.showing == "Pull")
        #expect(presenter.shows.last?.fades == false)
        // The pointer can arrive on the next view before it leaves the last.
        controller.leave(fetch)
        #expect(presenter.showing == "Pull")
    }

    @Test func aTooltipRightAfterAnotherShowsAtOnce() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        controller.leave(fetch)
        #expect(presenter.showing == nil)
        runtime.advance(by: 0.3)
        controller.hover(request(pull, "Pull"))
        #expect(presenter.showing == "Pull")
        #expect(presenter.shows.last?.fades == false)
    }

    @Test func aMomentLaterTheWaitComesBack() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        controller.leave(fetch)
        runtime.advance(by: 0.6)
        controller.hover(request(pull, "Pull"))
        #expect(presenter.showing == nil)
        runtime.advance(by: 0.4)
        #expect(presenter.showing == "Pull")
    }

    @Test func aPressTakesItAwayUntilThePointerLeaves() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        runtime.send(.press)
        #expect(presenter.showing == nil)
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 1)
        #expect(presenter.showing == nil)
        // Once it has left, the view's tooltip comes back after the whole
        // wait, since a press isn't the pointer moving on.
        controller.leave(fetch)
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.2)
        #expect(presenter.showing == nil)
        runtime.advance(by: 0.2)
        #expect(presenter.showing == "Fetch")
    }

    @Test func aPressDuringTheWaitStopsIt() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.2)
        runtime.send(.press)
        runtime.advance(by: 1)
        #expect(presenter.shows.isEmpty)
    }

    @Test func goingToTheBackgroundTakesItAway() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        runtime.send(.deactivated)
        #expect(presenter.showing == nil)
        #expect(runtime.watches == 0)
    }

    @Test func nothingShowsWhenRogaCantShowOne() {
        runtime.canShow = false
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 1)
        #expect(presenter.shows.isEmpty)
        #expect(runtime.watches == 0)
    }

    @Test func itWatchesForPressesOnlyWhileATooltipWaitsOrShows() {
        #expect(runtime.watches == 0)
        controller.hover(request(fetch, "Fetch"))
        #expect(runtime.watches == 1)
        runtime.advance(by: 0.5)
        controller.hover(request(pull, "Pull"))
        #expect(runtime.watches == 1)
        controller.leave(pull)
        #expect(runtime.watches == 0)
    }

    @Test func newWordsShowAtOnce() {
        var words = "Fetched just now"
        controller.hover(TooltipController.Request(
            owner: fetch,
            placement: .standard,
            anchor: { TooltipAnchor(rect: .zero, window: nil) },
            tooltip: { Tooltip(words) }
        ))
        runtime.advance(by: 0.5)
        words = "Fetched a minute ago"
        controller.refresh(fetch)
        #expect(presenter.showing == "Fetched a minute ago")
        #expect(presenter.shows.last?.fades == false)
        // Another view's words don't change this one's.
        controller.refresh(pull)
        #expect(presenter.shows.count == 2)
    }

    @Test func anotherPartOfAViewHasItsOwnTooltip() {
        controller.hover(request(fetch, "main", part: 1))
        runtime.advance(by: 0.5)
        controller.hover(request(fetch, "main", part: 1))
        #expect(presenter.shows.count == 1)
        controller.hover(request(fetch, "origin/main", part: 2))
        #expect(presenter.showing == "origin/main")
    }

    @Test func leavingAnotherViewLeavesTheTooltip() {
        controller.hover(request(fetch, "Fetch"))
        runtime.advance(by: 0.5)
        controller.leave(pull)
        #expect(presenter.showing == "Fetch")
    }

    @Test func aViewThatHasGoneShowsNothing() {
        controller.hover(TooltipController.Request(
            owner: fetch,
            placement: .standard,
            anchor: { nil },
            tooltip: { Tooltip("Fetch") }
        ))
        runtime.advance(by: 1)
        #expect(presenter.shows.isEmpty)
        #expect(!controller.isBusy)
    }
}

// MARK: Stand-ins

/// A clock that moves only when a test says, with timers that fire as it
/// passes them.
@MainActor
final class ManualRuntime: TooltipRuntime {
    var now: TimeInterval = 1000
    var canShow = true
    private var timers: [ManualTimer] = []
    private var handler: (@MainActor @Sendable (TooltipEvent) -> Void)?
    private(set) var watches = 0

    func after(_ delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) -> any TooltipTimer {
        let timer = ManualTimer(at: now + delay, action)
        timers.append(timer)
        return timer
    }

    func watch(_ handler: @escaping @MainActor @Sendable (TooltipEvent) -> Void) -> any TooltipWatch {
        self.handler = handler
        watches += 1
        return ManualWatch { [weak self] in
            self?.watches -= 1
            self?.handler = nil
        }
    }

    func advance(by seconds: TimeInterval) {
        now += seconds
        for timer in timers where timer.time <= now { timer.fire() }
        timers.removeAll { $0.isDone }
    }

    func send(_ event: TooltipEvent) { handler?(event) }

    final class ManualTimer: TooltipTimer {
        let time: TimeInterval
        private var action: (@MainActor @Sendable () -> Void)?
        var isDone: Bool { action == nil }

        init(at time: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) {
            self.time = time
            self.action = action
        }

        func fire() {
            let action = self.action
            self.action = nil
            action?()
        }

        func cancel() { action = nil }
    }

    final class ManualWatch: TooltipWatch {
        private var stopping: (() -> Void)?

        init(_ stopping: @escaping () -> Void) { self.stopping = stopping }

        func stop() {
            stopping?()
            stopping = nil
        }
    }
}

/// Keeps what would have been on the screen.
@MainActor
final class RecordingPresenter: TooltipPresenting {
    private(set) var shows: [(words: String, fades: Bool)] = []
    private(set) var showing: String?

    func show(_ tooltip: Tooltip, by anchor: TooltipAnchor, placement: TooltipPlacement, fades: Bool) {
        let words = String(tooltip.title.characters)
        shows.append((words, fades))
        showing = words
    }

    func hide() { showing = nil }
}
