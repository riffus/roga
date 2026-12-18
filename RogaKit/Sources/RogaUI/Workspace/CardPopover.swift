import AppKit
import MenuUI
import SwiftUI

extension View {
    /// Shows `content` on a card that floats under the view while
    /// `isPresented` is true, in place of SwiftUI's `popover`. Roga draws the
    /// card itself, as it draws a dropdown's list, so that it can open and
    /// close the way Roga's own things move rather than with the system
    /// popover's zoom: it fades in as it slides a few points from the view,
    /// and goes at once, as a menu does.
    ///
    /// It follows `isPresented` both ways, as `popover` does: a press
    /// elsewhere in the app, Escape, or Roga going to the background closes
    /// it and sets `isPresented` to false. A press on the view itself is left
    /// to the view, which closes it with `opensOnPress`, unless the view
    /// isn't what opens it. The content is read again each time the view
    /// updates, so it follows its arguments while it shows, and can close
    /// the card with `dismissCard`.
    ///
    /// - Parameters:
    ///   - placement: Where the card hangs from the view.
    ///   - motion: How the card comes in.
    ///   - takesKeys: Whether the card takes the keys as it opens, for one
    ///     with a field to type in, as Add Repositories has. The window under
    ///     it gets them back as it closes.
    ///   - opensOnPress: Whether the view opens and closes the card itself
    ///     with `opensOnPress`, as a button does. A press on a view that
    ///     doesn't, such as a name whose menu opened the card, closes it.
    func cardPopover<Content: View>(
        isPresented: Binding<Bool>,
        placement: CardPlacement = .below,
        motion: CardMotion = .fade,
        takesKeys: Bool = false,
        opensOnPress: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        background(CardPopoverAnchor(isPresented: isPresented, placement: placement, motion: motion, takesKeys: takesKeys, opensOnPress: opensOnPress, content: content))
    }
}

/// Where a card hangs from the view that opens it, while there's room for it
/// there. `CardPlace` says where it goes without.
enum CardPlacement {
    /// Under the view, lined up with its leading edge, or with its trailing
    /// edge when the card would reach past the window's. It slides down as it
    /// comes in.
    case below
    /// Over the view, lined up as a card under it is, for a view near the
    /// bottom of the window, such as the top of the message box. It slides up
    /// as it comes in.
    case above
    /// Beside the view's trailing edge, lined up with its top, so that what's
    /// under the view stays in sight. It slides in from the view's side.
    case trailing
    /// Beside the view's leading edge, lined up with its top, as for something
    /// at the window's right.
    case leading
}

extension CardPlacement {
    /// The sides to try, in order: the one asked for, the one across from it,
    /// and then the other two.
    var sides: [CardPlacement] {
        switch self {
        case .below: [.below, .above, .trailing, .leading]
        case .above: [.above, .below, .trailing, .leading]
        case .trailing: [.trailing, .leading, .below, .above]
        case .leading: [.leading, .trailing, .below, .above]
        }
    }
}

/// Where a card goes on the screen: inside Roga's window while it fits there,
/// and never off the screen or under the Dock.
struct CardPlace: Equatable {
    /// The card, without the room for its shadow.
    var frame: CGRect
    /// The side of the view it's on.
    var side: CardPlacement
    /// How far up it was moved from where that side would have it, to fit.
    /// It's negative for one that was moved down.
    var raised: CGFloat = 0

    /// Puts a card by what it hangs from, on the first side with room for all
    /// of it. With room on none, it goes on the side asked for and moves in
    /// from the edge, over what it hangs from if it has to.
    ///
    /// - Parameters:
    ///   - box: What it hangs from.
    ///   - edge: Where what it's lined up in ends on the right, which is the
    ///     window's edge, or the edge of the card it's opened from.
    ///   - window: Roga's window, even for a card opened from another card.
    ///   - screen: The part of the screen that the menu bar and the Dock leave.
    init(of size: CGSize, _ placement: CardPlacement, from box: CGRect, linedUpTo edge: CGFloat, in window: CGRect, on screen: CGRect) {
        let area = Self.area(for: size, by: box, in: window, on: screen)
        let places = placement.sides.map { ($0, Self.frame(of: size, $0, from: box, linedUpTo: edge)) }
        // Beside the view, it can slide up or down and still not cover it.
        let (side, frame) = places.first { side, frame in
            switch side {
            case .below, .above: area.contains(frame)
            case .trailing, .leading: frame.height <= area.height && frame.minX >= area.minX && frame.maxX <= area.maxX
            }
        } ?? places[0]
        let inside = Self.moved(frame, into: area)
        self.init(frame: inside, side: side, raised: inside.minY - frame.minY)
    }

    private init(frame: CGRect, side: CardPlacement, raised: CGFloat) {
        self.frame = frame
        self.side = side
        self.raised = raised
    }

    /// The same card at another size, as when a section arrives after it has
    /// opened. Its edge toward the view stays where it is: its top for a card
    /// under the view or beside it, and its bottom for one over it. It moves
    /// only as far as it has to so that all of it shows, and back again once
    /// it's smaller.
    func resized(to size: CGSize, from box: CGRect, in window: CGRect, on screen: CGRect) -> CardPlace {
        let y = side == .above ? frame.minY - raised : frame.maxY - raised - size.height
        let next = CGRect(origin: CGPoint(x: frame.minX, y: y), size: size)
        let inside = Self.moved(next, into: Self.area(for: size, by: box, in: window, on: screen))
        return CardPlace(frame: inside, side: side, raised: inside.minY - y)
    }

    /// Where a card of this size can be: in the window, a little in from its
    /// edges, or as far as the screen goes one way when the window is too small
    /// for it that way. A view closer to the window's side than that keeps its
    /// card lined up with it.
    private static func area(for size: CGSize, by box: CGRect, in window: CGRect, on screen: CGRect) -> CGRect {
        let margin = CardPopoverMetrics.screenMargin
        let screen = screen.insetBy(dx: margin, dy: margin)
        let inner = window.insetBy(dx: margin, dy: margin)
        let left = max(screen.minX, min(inner.minX, box.minX)), right = min(screen.maxX, max(inner.maxX, box.maxX))
        let bottom = max(screen.minY, inner.minY), top = min(screen.maxY, inner.maxY)
        let fitsAcross = right - left >= size.width, fitsDown = top - bottom >= size.height
        return CGRect(
            x: fitsAcross ? left : screen.minX, y: fitsDown ? bottom : screen.minY,
            width: fitsAcross ? right - left : screen.width, height: fitsDown ? top - bottom : screen.height
        )
    }

    /// A card on one side of the view, whether or not there's room.
    private static func frame(of size: CGSize, _ side: CardPlacement, from box: CGRect, linedUpTo edge: CGFloat) -> CGRect {
        let gap = CardPopoverMetrics.gap
        // At the view's leading edge, or with its trailing edge at the view's
        // when it would reach past the window's right edge, as from a button
        // at the end of the title row.
        let lined = box.minX + size.width <= edge ? box.minX : box.maxX - size.width
        let origin = switch side {
        case .below: CGPoint(x: lined, y: box.minY - gap - size.height)
        case .above: CGPoint(x: lined, y: box.maxY + gap)
        case .trailing: CGPoint(x: box.maxX + gap, y: box.maxY - size.height)
        case .leading: CGPoint(x: box.minX - gap - size.width, y: box.maxY - size.height)
        }
        return CGRect(origin: origin, size: size)
    }

    /// Moves a card in from the edges it's past. One that's taller than the
    /// area keeps its top in sight, where its title is.
    private static func moved(_ frame: CGRect, into area: CGRect) -> CGRect {
        CGRect(
            x: max(min(frame.minX, area.maxX - frame.width), area.minX),
            y: min(max(frame.minY, area.minY), area.maxY - frame.height),
            width: frame.width, height: frame.height
        )
    }
}

/// How a card comes in.
enum CardMotion {
    /// It fades in as it slides a few points from the view.
    case fade
    /// It slides out from the view's side at its full height, as a drawer
    /// does, for a tall card, which a few points hardly move.
    case drawer
}

/// Closes the card a view is on, as `dismiss` closes a popover, which it can't
/// do for a card. Off a card it does nothing.
struct DismissCardAction {
    fileprivate let close: () -> Void
    /// Where the card hangs from, and the side of it the card is on, for
    /// something the card opens as it goes to hang there instead. Nil off a
    /// card.
    fileprivate(set) var place: () -> MenuAnchor.Place? = { nil }

    func callAsFunction() {
        close()
    }
}

extension EnvironmentValues {
    /// Closes the card the view is on (`cardPopover`).
    @Entry var dismissCard = DismissCardAction(close: {})
    /// How tall the card the view is on can be without leaving its window, for
    /// one with a list that can be as tall as there's room for. The title row
    /// stays in sight.
    @Entry var cardRoom: CGFloat = 600
}

/// How the card looks and moves.
enum CardPopoverMetrics {
    /// The space between the view and the card.
    static let gap: CGFloat = 4
    /// As round as a dropdown's list and the cards in the window.
    static let cornerRadius: CGFloat = 12
    /// The card's own white, and a step lighter than the window in the dark,
    /// as a dropdown's list is.
    static let fill = Palette.gray(light: 1.0, dark: 0.231)
    /// The line around the card, which only just shows against the shadow:
    /// 8% black, or 10% white in the dark.
    static let line = Palette.shade(light: 0.08, dark: 0.10)
    /// The lines between the card's sections: 10% black, or 8% white in the
    /// dark, where the window's own separator would hardly show on the card's
    /// gray.
    static let divider = Palette.shade(light: 0.10, dark: 0.08)
    /// The soft shadow under the card, wide and faint, a little lower than
    /// the card so that it's mostly under it, and a darker one close to its
    /// edge. The dark has stronger ones, since a shadow hardly shows on gray.
    static let shadow = black(light: 0.30, dark: 0.70)
    static let shadowRadius: CGFloat = 12
    static let shadowDrop: CGFloat = 6
    static let edgeShadow = black(light: 0.12, dark: 0.40)
    /// The room around the card in its window for the shadow to fade out in,
    /// more under it, where the shadow falls.
    static let shadowRoom = EdgeInsets(top: 20, leading: 26, bottom: 34, trailing: 26)
    /// How far above its place the card starts, and slides down from.
    static let travel: CGFloat = 6
    /// How long the card takes to come in.
    static let openDuration = 0.16
    /// How long a drawer takes to slide out, which has much further to go.
    static let drawerDuration = 0.2
    /// How long the shadow on the view's side of a drawer takes to come in
    /// once the drawer is out, since it would lie on the view until then.
    static let drawerShadowDuration = 0.08
    /// The space kept between the card and the edges of the window and the
    /// screen.
    static let screenMargin: CGFloat = 8

    /// Black at one opacity in the light theme and another in the dark, for a
    /// shadow, which darkens in both.
    private static func black(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { @Sendable appearance in
            NSColor(white: 0, alpha: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
    }
}

/// The view behind the one the card hangs from, which knows where that view
/// is in its window.
private struct CardPopoverAnchor<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let placement: CardPlacement
    let motion: CardMotion
    let takesKeys: Bool
    let opensOnPress: Bool
    let content: () -> Content

    func makeCoordinator() -> CardPopoverController<Content> {
        CardPopoverController()
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        let controller = context.coordinator
        let isPresented = $isPresented
        controller.closedByItself = { isPresented.wrappedValue = false }
        controller.reducesMotion = context.environment.accessibilityReduceMotion
        controller.placement = placement
        controller.motion = motion
        controller.takesKeys = takesKeys
        controller.leavesPressesToAnchor = opensOnPress
        if controller.opens(self.isPresented), view.window != nil {
            controller.show(content(), from: view, at: view.bounds)
        } else {
            controller.close()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: CardPopoverController<Content>) {
        coordinator.close()
    }
}

/// A card at the place a menu opened from, such as a row in history, or
/// where the refs card was when one of its menus ran something, as
/// `AnchoredPopover` shows a popover there (decision 83). It
/// goes on the side the place says, or the side that faces the middle of the
/// window, and under a row in history. A press on the row closes it.
struct AnchoredCard<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let place: MenuAnchor.Place?
    var takesKeys = false
    @ViewBuilder let content: () -> Content

    func makeCoordinator() -> CardPopoverController<Content> {
        CardPopoverController()
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        let controller = context.coordinator
        let isPresented = $isPresented
        controller.closedByItself = { isPresented.wrappedValue = false }
        controller.reducesMotion = context.environment.accessibilityReduceMotion
        controller.takesKeys = takesKeys
        controller.leavesPressesToAnchor = false
        if controller.opens(self.isPresented), let place, let anchor = place.view, anchor.window != nil {
            controller.placement = Self.placement(at: place)
            controller.show(content(), from: anchor, at: place.rect)
        } else {
            controller.close()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: CardPopoverController<Content>) {
        coordinator.close()
    }

    /// The side a place asks for, as a card's placement. Above or below a
    /// row, which history asks for, is under it, or over it without room.
    static func placement(at place: MenuAnchor.Place) -> CardPlacement {
        let top: NSRectEdge = place.view?.isFlipped == true ? .minY : .maxY
        return switch place.edge ?? place.edgeTowardMiddle {
        case .maxX: .trailing
        case .minX: .leading
        // Where another card was that hung over its view.
        case top: .above
        default: .below
        }
    }
}

/// The card while it shows: a window of its own over the view's, as a
/// dropdown's list is, so that it can reach past the window's edges when the
/// window is too small for it. The card draws its own soft shadow in room the window keeps
/// around it, since the system's window shadow is tight and dark at the edge.
/// The window takes the keys only when something in it needs them, such as
/// text being selected, so the window under it keeps its focus, unless the
/// card is one to type in.
@MainActor
final class CardPopoverController<Content: View>: NSObject {
    var closedByItself: () -> Void = {}
    var reducesMotion = false
    var placement = CardPlacement.below
    var motion = CardMotion.fade
    var takesKeys = false
    /// Whether a press on what the card hangs from is left to it, for a button
    /// that closes the card itself with `opensOnPress`. A press on a row the
    /// card hangs from closes it, as a press anywhere else does.
    var leavesPressesToAnchor = true
    private var panel: CardPopoverPanel?
    private var host: NSHostingView<CardPopoverCard<Content>>?
    private weak var anchor: NSView?
    /// What the card hangs from, in `anchor`'s coordinates.
    private var anchorRect = NSRect.zero
    /// How tall the card can be inside its window.
    private var room: CGFloat = 600
    /// Where the card is, which says what side of the view it's on.
    private var place: CardPlace?
    private var monitor: Any?
    /// Watches for the menu that opened the card to give up the keys.
    private var keysFromMenu: NSObjectProtocol?
    private var observers: [NSObjectProtocol] = []
    /// When the card last closed itself, on the clock that `systemUptime`
    /// reads, until the view says it's closed.
    private var closedItselfAt: TimeInterval?

    /// Whether the view saying the card is open should open it. Just after the
    /// card closed itself, as on Escape, SwiftUI can update the view once more
    /// with what it said before, which would open the card again a moment after it went. So until
    /// the view says the card is closed, or for a second at most, it stays
    /// closed.
    func opens(_ isPresented: Bool) -> Bool {
        guard isPresented else {
            closedItselfAt = nil
            return false
        }
        if let closedItselfAt, ProcessInfo.processInfo.systemUptime - closedItselfAt < 1 {
            return false
        }
        closedItselfAt = nil
        return true
    }

    /// Shows the card hanging from `rect` in `anchor`, or if it's showing,
    /// gives it the content's new arguments.
    func show(_ content: Content, from anchor: NSView, at rect: NSRect) {
        if let host {
            // Already showing: follow the content's arguments.
            host.rootView = card(content)
            return
        }
        guard let window = anchor.window else { return }
        self.anchor = anchor
        anchorRect = rect
        let panel = CardPopoverPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The card draws its own shadow, which is softer than a window's.
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = window.effectiveAppearance
        // In its window before it's measured, which is when its views
        // appear, so that a field that asks for the focus as it appears has
        // a window to take it in.
        let box = Self.box(of: rect, in: anchor, window)
        let outer = Self.rogaWindow(under: window).frame
        room = switch placement {
        case .above: outer.maxY - TitleBar.height - box.maxY - CardPopoverMetrics.gap
        case .below: box.minY - outer.minY - CardPopoverMetrics.gap - CardPopoverMetrics.screenMargin
        case .trailing, .leading: box.maxY - outer.minY - CardPopoverMetrics.screenMargin
        }
        let host = CardPopoverHostingView(rootView: card(content))
        let stage = CardStage(card: host)
        panel.contentView = stage
        // On a card, what it's lined up in is the card.
        let edge = window.frame.maxX - (window is CardPopoverPanel ? CardPopoverMetrics.shadowRoom.trailing : 0)
        let place = CardPlace(
            of: Self.withoutShadow(CardStage.settledSize(of: host)), placement,
            from: box, linedUpTo: edge, in: outer, on: Self.screen(of: window, by: box)
        )
        self.place = place
        self.panel = panel
        self.host = host

        // The window is where it belongs from the start, and the card comes in
        // inside it. A window that slides in is sent to the size it had when it
        // set out, so content that arrived on the way threw it out of place
        // until the slide was over.
        panel.setFrame(Self.withShadow(place.frame), display: false)
        let side: NSRectEdge = switch place.side {
        case .below: .maxY
        case .above: .minY
        case .trailing: .minX
        case .leading: .maxX
        }
        window.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        if takesKeys {
            if let keyWindow = NSApp.keyWindow, keyWindow !== window {
                // A menu whose command opened the card still has the keys, and
                // gives them to the window it opened over as it finishes,
                // without either window saying so, which would take them from
                // the card. So the card takes them once the menu is done, which
                // also keeps the focus of a field that asked for it as the card
                // appeared.
                keysFromMenu = NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
                    DispatchQueue.main.async { self?.takeKeysFromMenu() }
                }
            } else {
                panel.makeKey()
            }
        }
        stage.bringIn(motion, from: side, reducesMotion: reducesMotion)
        watch(window)
    }

    /// Takes the card away at once, as a menu goes, rather than with a fade.
    /// A fade is run by the main thread, which a table or a button holds
    /// until the mouse button comes up, and which the window under the card
    /// keeps busy for a moment as it gets the keys back, so the card lingered
    /// after whatever closed it.
    func close() {
        guard let panel else { return }
        stopWatching()
        self.panel = nil
        host = nil
        place = nil
        let hadKeys = panel.isKeyWindow
        let parent = panel.parent
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        // Out of its window, so that its views' `onDisappear` runs now, as
        // New Branch's does to start from the worktree's branch again.
        panel.contentView = nil
        // The keys go back to the window under it, if the card had them.
        if hadKeys, let parent, parent.isVisible {
            parent.makeKey()
        }
    }

    /// Closes the card and tells the view, for a close the view didn't ask for.
    private func dismiss() {
        guard panel != nil else { return }
        closedItselfAt = ProcessInfo.processInfo.systemUptime
        closedByItself()
        close()
    }

    private func card(_ content: Content) -> CardPopoverCard<Content> {
        CardPopoverCard(content: content, room: room) { [weak self] size in
            self?.resize(to: size)
        } dismiss: { [weak self] in
            self?.dismiss()
        } place: { [weak self] in
            self?.menuPlace
        }
    }

    /// What the card hangs from, for something it opens as it goes.
    private var menuPlace: MenuAnchor.Place? {
        guard let anchor else { return nil }
        let edge: NSRectEdge = switch place?.side ?? placement {
        case .above: anchor.isFlipped ? .minY : .maxY
        case .below: anchor.isFlipped ? .maxY : .minY
        case .trailing: .maxX
        case .leading: .minX
        }
        return MenuAnchor.Place(view: anchor, rect: anchorRect, edge: edge)
    }

    /// Takes the size its content has now, as when a section arrives after the
    /// branch's next look, and stays where all of it shows. The size is the
    /// window's, with the room for the shadow.
    private func resize(to size: CGSize) {
        guard let panel, let anchor, let window = anchor.window, var place, size.width > 0, size.height > 0 else { return }
        // It goes where its window does, so it starts from where it is now.
        place.frame = Self.withoutShadow(panel.frame)
        let next = place.resized(
            to: Self.withoutShadow(size), from: Self.box(of: anchorRect, in: anchor, window),
            in: Self.rogaWindow(under: window).frame, on: Self.screen(of: window, by: place.frame)
        )
        self.place = next
        let frame = Self.withShadow(next.frame)
        guard panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
    }

    /// The window a card belongs in, under any cards and sheets, such as
    /// Settings, that it was opened from.
    private static func rogaWindow(under window: NSWindow) -> NSWindow {
        var window = window
        while let under = window.sheetParent ?? (window is CardPopoverPanel ? window.parent : nil) { window = under }
        return window
    }

    /// The part of a window's screen that the menu bar and the Dock leave.
    private static func screen(of window: NSWindow, by box: CGRect) -> CGRect {
        (window.screen ?? NSScreen.main)?.visibleFrame ?? box.insetBy(dx: -2000, dy: -2000)
    }

    private static func withoutShadow(_ size: CGSize) -> CGSize {
        let room = CardPopoverMetrics.shadowRoom
        return CGSize(width: size.width - room.leading - room.trailing, height: size.height - room.top - room.bottom)
    }

    private static func withoutShadow(_ frame: CGRect) -> CGRect {
        let room = CardPopoverMetrics.shadowRoom
        return CGRect(origin: CGPoint(x: frame.minX + room.leading, y: frame.minY + room.bottom), size: withoutShadow(frame.size))
    }

    private static func withShadow(_ card: CGRect) -> CGRect {
        let room = CardPopoverMetrics.shadowRoom
        return CGRect(
            x: card.minX - room.leading, y: card.minY - room.bottom,
            width: card.width + room.leading + room.trailing, height: card.height + room.top + room.bottom
        )
    }

    /// Where a rectangle in a view is on the screen.
    private static func box(of rect: NSRect, in anchor: NSView, _ window: NSWindow) -> CGRect {
        window.convertToScreen(anchor.convert(rect, to: nil))
    }

    /// Where the card is on the screen, inside the room for its shadow.
    private var cardFrame: CGRect? {
        panel.map { Self.withoutShadow($0.frame) }
    }

    // MARK: What closes it

    private func watch(_ window: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            return handle(event)
        }
        let center = NotificationCenter.default
        let dismiss: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
        observers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main, using: dismiss),
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main, using: dismiss),
            center.addObserver(forName: NSWindow.willMiniaturizeNotification, object: window, queue: .main, using: dismiss),
        ]
    }

    /// Takes the keys, once, after the menu that opened the card has given
    /// them to the window under it.
    private func takeKeysFromMenu() {
        if let keysFromMenu { NotificationCenter.default.removeObserver(keysFromMenu) }
        keysFromMenu = nil
        panel?.makeKey()
    }

    private func stopWatching() {
        if let keysFromMenu { NotificationCenter.default.removeObserver(keysFromMenu) }
        keysFromMenu = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let panel else { return event }
        if event.type == .keyDown {
            // Escape, as it closes a popover, unless a dropdown's list is open
            // on the card, which Escape closes first.
            guard event.keyCode == 53, panel.childWindows?.isEmpty ?? true else { return event }
            dismiss()
            return nil
        }
        // A press in a window of the card's own, such as a dropdown's list,
        // is a press on the card.
        if let window = event.window, window !== panel, Self.isWindow(window, on: panel) {
            return event
        }
        if event.window === panel {
            // The room for the shadow is the card's window too, but a press
            // there is outside the card. It closes the card and goes no
            // further, since it can't reach the window under it.
            let point = panel.convertPoint(toScreen: event.locationInWindow)
            if let cardFrame, !cardFrame.contains(point) {
                dismiss()
                return nil
            }
            return event
        }
        // A press on the view is the view's, which closes the card itself, so
        // that it doesn't close here and open again there. If the card has
        // the keys, the view's window gets them back first, as it does when a
        // press elsewhere closes the card, since a window without them takes
        // a press only as a click that brings it forward.
        if leavesPressesToAnchor, let anchor, event.window === anchor.window,
           anchorRect.contains(anchor.convert(event.locationInWindow, from: nil)) {
            if panel.isKeyWindow { anchor.window?.makeKey() }
            return event
        }
        // A press elsewhere closes the card and still does what it does, as
        // it does with a popover.
        dismiss()
        return event
    }

    /// Whether a window is one the card's window holds, or one of theirs.
    private static func isWindow(_ window: NSWindow, on panel: NSWindow) -> Bool {
        var parent = window.parent
        while let next = parent {
            if next === panel { return true }
            parent = next.parent
        }
        return false
    }
}

/// The card's window, which takes the keys only when something in it asks.
private final class CardPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// What fills the card's window: the card, which comes in inside it, so that
/// the window is where it belongs from the start.
///
/// The layers move the card, rather than the views, so that it comes in
/// smoothly while the main thread still lays out a long list.
final class CardStage: NSView {
    private let card: NSView
    /// The side a drawer is sliding out from, until it's out.
    private var drawerSide: NSRectEdge?
    /// Goes up as the card sets out, so that only the last one to arrive ends
    /// the motion.
    private var departures = 0

    init(card: NSView) {
        self.card = card
        super.init(frame: .zero)
        wantsLayer = true
        card.wantsLayer = true
        addSubview(card)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// How big a card's view wants to be once its content has said how big it
    /// is. A list that's as tall as its rows knows that only after it has been
    /// laid out, which gives it another height to lay out.
    static func settledSize(of card: NSView) -> CGSize {
        var size = card.fittingSize
        for _ in 0..<4 {
            card.setFrameSize(size)
            card.layoutSubtreeIfNeeded()
            let next = card.fittingSize
            if next == size { break }
            size = next
        }
        return size
    }

    /// Brings the card in from the side of it that the view it hangs from is
    /// on.
    func bringIn(_ motion: CardMotion, from side: NSRectEdge, reducesMotion: Bool) {
        if motion == .drawer, !reducesMotion {
            drawerSide = side
            slideOut(from: Self.drawerTravel(of: bounds.size, along: side))
            return
        }
        let timing = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = CardPopoverMetrics.openDuration
        fade.timingFunction = timing
        card.layer?.add(fade, forKey: "fade")
        guard !reducesMotion else { return }
        card.layer?.add(Self.slide(CardPopoverMetrics.travel, from: side, duration: CardPopoverMetrics.openDuration), forKey: "slide")
    }

    /// Slides the card out from its side, with what hasn't come out yet cut
    /// off at the edge the card rests on.
    private func slideOut(from distance: CGFloat) {
        guard let side = drawerSide else { return }
        departures += 1
        let departure = departures
        let duration = CardPopoverMetrics.drawerDuration, shadow = CardPopoverMetrics.drawerShadowDuration

        let opening = CALayer()
        opening.backgroundColor = .black
        opening.frame = Self.opening(in: bounds, from: side)
        let rest = CALayer()
        rest.backgroundColor = .black
        rest.frame = bounds
        let mask = CALayer()
        mask.frame = bounds
        mask.addSublayer(opening)
        mask.addSublayer(rest)
        let reveal = CAKeyframeAnimation(keyPath: "opacity")
        reveal.values = [0, 0, 1]
        reveal.keyTimes = [0, NSNumber(value: duration / (duration + shadow)), 1]
        reveal.duration = duration + shadow

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.departures == departure else { return }
                self.drawerSide = nil
                self.layer?.mask = nil
            }
        }
        layer?.mask = mask
        rest.add(reveal, forKey: "reveal")
        card.layer?.add(Self.slide(distance, from: side, duration: duration), forKey: "slide")
        CATransaction.commit()
    }

    /// The card fills the window, whatever size it was measured at.
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        card.frame = bounds
    }

    /// Content that arrives while the drawer is on its way makes it longer. It
    /// goes on from where it is, with more to come, rather than jump to where
    /// the longer one would be by now.
    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        super.setFrameSize(size)
        guard let side = drawerSide, size != old else { return }
        let left = abs(card.layer?.presentation()?.value(forKeyPath: Self.keyPath(side)) as? CGFloat ?? 0)
        slideOut(from: max(0, left + Self.drawerTravel(of: size, along: side) - Self.drawerTravel(of: old, along: side)))
    }

    private static func keyPath(_ side: NSRectEdge) -> String {
        side == .minX || side == .maxX ? "transform.translation.x" : "transform.translation.y"
    }

    /// Moves a card to its place from this far off, on the side it comes from.
    static func slide(_ distance: CGFloat, from side: NSRectEdge, duration: TimeInterval) -> CABasicAnimation {
        let slide = CABasicAnimation(keyPath: keyPath(side))
        slide.fromValue = side == .minX || side == .minY ? -distance : distance
        slide.toValue = 0
        slide.duration = duration
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
        return slide
    }

    /// How far a drawer in a window of this size slides, which is as far as
    /// the card is long, without the room for its shadow.
    static func drawerTravel(of size: CGSize, along side: NSRectEdge) -> CGFloat {
        let room = CardPopoverMetrics.shadowRoom
        return switch side {
        case .minX, .maxX: size.width - room.leading - room.trailing
        default: size.height - room.top - room.bottom
        }
    }

    /// The part of the window a drawer shows in on its way: all of it up to
    /// the edge it comes out of, and none of the room for the shadow past that
    /// edge.
    static func opening(in bounds: CGRect, from side: NSRectEdge) -> CGRect {
        let room = CardPopoverMetrics.shadowRoom
        let hidden = switch side {
        case .minX: room.leading
        case .maxX: room.trailing
        case .maxY: room.top
        default: room.bottom
        }
        return bounds.divided(atDistance: hidden, from: CGRectEdge(rectEdge: side)).remainder
    }
}

/// The card's view, which takes a click without its window having to come
/// forward first.
private final class CardPopoverHostingView<Content: View>: NSHostingView<CardPopoverCard<Content>> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The content on a rounded card with a line around it that only just shows
/// and a soft shadow under it, as the Claude app draws its own menus, in the
/// room its window keeps for the shadow. It says how big the window needs to
/// be as the content changes.
struct CardPopoverCard<Content: View>: View {
    let content: Content
    let room: CGFloat
    let sized: (CGSize) -> Void
    let dismiss: () -> Void
    let place: () -> MenuAnchor.Place?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CardPopoverMetrics.cornerRadius, style: .continuous)
        content
            .environment(\.dismissCard, DismissCardAction(close: dismiss, place: place))
            .environment(\.cardRoom, room)
            .background(CardPopoverMetrics.fill)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(CardPopoverMetrics.line, lineWidth: 1)
            }
            .background {
                // Each shadow from its own copy of the card, so that the one
                // at the edge doesn't shadow the wide one as well.
                ZStack {
                    shape
                        .fill(CardPopoverMetrics.fill)
                        .shadow(color: CardPopoverMetrics.shadow, radius: CardPopoverMetrics.shadowRadius, y: CardPopoverMetrics.shadowDrop)
                    shape
                        .fill(CardPopoverMetrics.fill)
                        .shadow(color: CardPopoverMetrics.edgeShadow, radius: 1, y: 1)
                }
            }
            .accessibilityElement(children: .contain)
            .padding(CardPopoverMetrics.shadowRoom)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { sized($0) }
    }
}

/// A line between the sections of a card, which stops short of its edges as
/// the words do, so that it doesn't meet the line around the card.
struct CardDivider: View {
    /// How far in from the card's edges, which is where the sections' words
    /// start.
    var inset: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(CardPopoverMetrics.divider)
            .frame(height: 1)
            .padding(.horizontal, inset)
            .accessibilityHidden(true)
    }
}
