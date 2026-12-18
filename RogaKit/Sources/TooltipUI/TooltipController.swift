import AppKit

/// How long a tooltip waits and fades.
public struct TooltipTiming: Sendable {
    /// How long the pointer rests on a view before its tooltip shows. The
    /// system's wait is about a second.
    public var delay: TimeInterval
    /// How soon after a tooltip goes the next one shows at once, so that
    /// moving along a row of buttons reads each one without waiting again.
    public var warmth: TimeInterval
    /// How long a tooltip that waited takes to fade in.
    public var fade: TimeInterval

    public static let standard = TooltipTiming(delay: 0.4, warmth: 0.5, fade: 0.12)

    /// How long to wait before showing a tooltip, given when the last one
    /// went.
    func wait(now: TimeInterval, lastHidden: TimeInterval?) -> TimeInterval {
        guard let lastHidden, now - lastHidden <= warmth else { return delay }
        return 0
    }
}

/// Where a view is on the screen, which its tooltip hangs from, and the
/// window it's in.
struct TooltipAnchor {
    var rect: CGRect
    var window: NSWindow?
}

/// Shows Roga's tooltips and takes them away, one at a time, for the view
/// under the pointer.
///
/// A view asks for its tooltip when the pointer arrives and says when it
/// leaves; `View.tooltip(_:edge:alignment:)` and `TooltipArea` do that. The tooltip
/// shows after `TooltipTiming.delay`, or at once while another one is
/// showing or has just gone. A press, a key or a scroll takes it away until
/// the pointer leaves the view, as a system tooltip goes, and so does Roga
/// going to the background.
///
/// It watches for presses and keys only while a tooltip waits or shows, so
/// that a window with no tooltip under the pointer costs nothing.
@MainActor
public final class TooltipController {
    public static let shared = TooltipController()

    /// A view asking for its tooltip while the pointer is over it.
    struct Request {
        /// The view, or what tracks the pointer for it.
        var owner: AnyHashable
        /// The part of the view under the pointer, for a view that draws
        /// several things with their own tooltips.
        var part: AnyHashable?
        var placement: TooltipPlacement
        /// Where the view is now, or nil once it's out of its window.
        var anchor: () -> TooltipAnchor?
        /// What the tooltip says now.
        var tooltip: () -> Tooltip?

        func isSame(as other: Request) -> Bool {
            owner == other.owner && part == other.part
        }
    }

    let timing: TooltipTiming
    private let presenter: any TooltipPresenting
    private let runtime: any TooltipRuntime
    /// The request whose wait is running.
    private var pending: Request?
    private var timer: (any TooltipTimer)?
    /// The request whose tooltip shows.
    private(set) var shown: Request?
    /// When the last tooltip went as the pointer moved on, which makes the
    /// next one show at once for a moment.
    private var lastHidden: TimeInterval?
    /// A view whose tooltip a press or a key took away, which stays away
    /// until the pointer leaves it.
    private var held: AnyHashable?
    private var watch: (any TooltipWatch)?

    init(timing: TooltipTiming = .standard, presenter: any TooltipPresenting = TooltipPanelPresenter(), runtime: any TooltipRuntime = LiveTooltipRuntime()) {
        self.timing = timing
        self.presenter = presenter
        self.runtime = runtime
    }

    /// Whether a wait or a tooltip is running, which is while it watches for
    /// presses and keys.
    var isBusy: Bool { pending != nil || shown != nil }

    /// The pointer arrived on a view, or on another part of one.
    func hover(_ request: Request) {
        guard held != request.owner else { return }
        if let shown, shown.isSame(as: request) { return }
        cancelWait()
        let wait = shown == nil ? timing.wait(now: runtime.now, lastHidden: lastHidden) : 0
        guard wait > 0 else {
            show(request, fades: false)
            return
        }
        pending = request
        startWatching()
        timer = runtime.after(wait) { [weak self] in
            guard let self, let request = pending else { return }
            pending = nil
            timer = nil
            show(request, fades: true)
        }
    }

    /// The pointer left a view, or its view left the window.
    func leave(_ owner: AnyHashable) {
        if pending?.owner == owner { cancelWait() }
        if shown?.owner == owner { hide(warm: true) }
        if held == owner { held = nil }
        stopWatchingWhenIdle()
    }

    /// What a view's tooltip says changed, which a tooltip that shows takes
    /// at once.
    func refresh(_ owner: AnyHashable) {
        guard let shown, shown.owner == owner else { return }
        show(shown, fades: false)
    }

    /// Takes the tooltip away for a press, a key or a scroll, and keeps that
    /// view's tooltip away until the pointer leaves it.
    func dismiss() {
        guard let owner = shown?.owner ?? pending?.owner else { return }
        held = owner
        cancelWait()
        hide(warm: false)
        stopWatchingWhenIdle()
    }

    /// Takes every tooltip away and forgets the views, as Roga goes to the
    /// background.
    func reset() {
        held = nil
        cancelWait()
        hide(warm: false)
        stopWatchingWhenIdle()
    }

    private func show(_ request: Request, fades: Bool) {
        // A drag, Roga in the background, or a view that has gone shows
        // nothing.
        guard runtime.canShow, let anchor = request.anchor(), let tooltip = request.tooltip() else {
            hide(warm: false)
            stopWatchingWhenIdle()
            return
        }
        presenter.show(tooltip, by: anchor, placement: request.placement, fades: fades && shown == nil)
        shown = request
        startWatching()
    }

    private func hide(warm: Bool) {
        guard shown != nil else { return }
        shown = nil
        presenter.hide()
        lastHidden = warm ? runtime.now : nil
    }

    private func cancelWait() {
        timer?.cancel()
        timer = nil
        pending = nil
    }

    private func startWatching() {
        guard watch == nil else { return }
        watch = runtime.watch { [weak self] event in
            switch event {
            case .press: self?.dismiss()
            case .deactivated: self?.reset()
            }
        }
    }

    private func stopWatchingWhenIdle() {
        guard !isBusy else { return }
        watch?.stop()
        watch = nil
    }
}

// MARK: What the controller runs on

/// What takes a tooltip away.
enum TooltipEvent {
    /// A mouse button, a key or the scroll wheel.
    case press
    /// Roga went to the background.
    case deactivated
}

/// Puts a tooltip on the screen and takes it off.
@MainActor
protocol TooltipPresenting: AnyObject {
    func show(_ tooltip: Tooltip, by anchor: TooltipAnchor, placement: TooltipPlacement, fades: Bool)
    func hide()
}

/// The clock, the timers and the events the controller works from, which
/// tests replace.
@MainActor
protocol TooltipRuntime {
    var now: TimeInterval { get }
    /// Whether a tooltip can show now: Roga is in front and no mouse button
    /// is down.
    var canShow: Bool { get }
    func after(_ delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) -> any TooltipTimer
    func watch(_ handler: @escaping @MainActor @Sendable (TooltipEvent) -> Void) -> any TooltipWatch
}

@MainActor
protocol TooltipTimer: AnyObject {
    func cancel()
}

@MainActor
protocol TooltipWatch: AnyObject {
    func stop()
}

/// The real clock, timers and events.
struct LiveTooltipRuntime: TooltipRuntime {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var canShow: Bool { NSApp.isActive && NSEvent.pressedMouseButtons == 0 }

    func after(_ delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) -> any TooltipTimer {
        LiveTimer(delay, action)
    }

    func watch(_ handler: @escaping @MainActor @Sendable (TooltipEvent) -> Void) -> any TooltipWatch {
        LiveWatch(handler)
    }

    /// A timer in the run loop's common modes, so that it fires while a
    /// menu or a drag holds the main thread in its own mode.
    private final class LiveTimer: TooltipTimer {
        private let timer: Timer

        init(_ delay: TimeInterval, _ action: @escaping @MainActor @Sendable () -> Void) {
            timer = Timer(timeInterval: delay, repeats: false) { _ in
                MainActor.assumeIsolated { action() }
            }
            RunLoop.main.add(timer, forMode: .common)
        }

        func cancel() { timer.invalidate() }
    }

    /// Presses, keys and scrolls in Roga's windows, and Roga going to the
    /// background. The events still go on to where they were going.
    private final class LiveWatch: TooltipWatch {
        private var monitor: Any?
        private var observer: (any NSObjectProtocol)?

        init(_ handler: @escaping @MainActor @Sendable (TooltipEvent) -> Void) {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]) { event in
                MainActor.assumeIsolated { handler(.press) }
                return event
            }
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler(.deactivated) }
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            if let observer { NotificationCenter.default.removeObserver(observer) }
            monitor = nil
            observer = nil
        }
    }
}
