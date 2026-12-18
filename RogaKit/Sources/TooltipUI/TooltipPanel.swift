import AppKit
import SwiftUI

/// Shows tooltips in one borderless window that's made the first time one
/// shows and kept for the next.
///
/// The window is a child of the window the view is in, so it moves with it
/// and sits above a card or a sheet the view is on. It ignores the mouse, so
/// that it can't take the pointer from the view it explains.
@MainActor
final class TooltipPanelPresenter: TooltipPresenting {
    private var panel: TooltipPanel?
    private var host: NSHostingView<TooltipCard>?
    private let timing: TooltipTiming

    init(timing: TooltipTiming = .standard) {
        self.timing = timing
    }

    func show(_ tooltip: Tooltip, by anchor: TooltipAnchor, placement: TooltipPlacement, fades: Bool) {
        guard let window = anchor.window, window.isVisible else { return }
        let frame = windowFrame(for: tooltip, by: anchor.rect, placement, on: Self.screen(for: anchor.rect, window).visibleFrame)
        let (panel, _) = parts()
        panel.appearance = window.effectiveAppearance
        panel.setFrame(frame, display: false)
        let fades = fades && timing.fade > 0 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = fades ? 0 : 1
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
        guard fades else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = timing.fade
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    /// Where the tooltip's window goes, with the room around the tooltip for
    /// its shadow, after it's given the tooltip to show.
    func windowFrame(for tooltip: Tooltip, by rect: CGRect, _ placement: TooltipPlacement, on screen: CGRect) -> CGRect {
        let (_, host) = parts()
        host.rootView = TooltipCard(tooltip: tooltip)
        let room = TooltipMetrics.shadowRoom
        let size = host.fittingSize
        let card = CGSize(width: size.width - 2 * room, height: size.height - 2 * room)
        return TooltipPlace(of: card, by: rect, placement, on: screen).frame.insetBy(dx: -room, dy: -room)
    }

    /// Takes the tooltip away at once, as a system tooltip goes. A fade out
    /// would linger under a press, since a button holds the main thread until
    /// the mouse button comes up.
    func hide() {
        guard let panel, panel.isVisible || panel.parent != nil else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func parts() -> (TooltipPanel, NSHostingView<TooltipCard>) {
        if let panel, let host { return (panel, host) }
        let panel = TooltipPanel()
        let host = NSHostingView(rootView: TooltipCard(tooltip: Tooltip("")))
        // The window is sized here, from what the tooltip measures, rather
        // than by sizes the hosting view would give it. Without its
        // intrinsic size, the hosting view measures nothing.
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        self.panel = panel
        self.host = host
        return (panel, host)
    }

    /// The screen the view is on, which may not be the one most of its
    /// window is on.
    private static func screen(for rect: CGRect, _ window: NSWindow) -> NSScreen {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(middle) } ?? window.screen ?? NSScreen.screens[0]
    }
}

/// The tooltip's window, which never takes the keys, the mouse or a place in
/// the Window menu.
final class TooltipPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        // The tooltip draws its own shadow, which is softer than a window's.
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
