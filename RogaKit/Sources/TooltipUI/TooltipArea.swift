import AppKit

/// A part of an AppKit view with a tooltip of its own, such as a badge that a
/// row draws rather than having a view for it.
public struct TooltipPart {
    /// What tells this part from the view's others.
    public var id: AnyHashable
    /// Where it is, in the view's coordinates.
    public var rect: NSRect
    public var tooltip: Tooltip

    public init(id: AnyHashable, rect: NSRect, tooltip: Tooltip) {
        self.id = id
        self.rect = rect
        self.tooltip = tooltip
    }
}

/// Shows Roga's tooltips for an AppKit view, in place of `toolTip` or
/// `addToolTip(_:owner:userData:)`: for the whole view, or for the part of it
/// under the pointer.
///
/// It tracks the pointer over the view's visible part while Roga is in
/// front. The view doesn't keep it, so keep it in a property of the view, and
/// call `remove()` before the view goes for good.
@MainActor
public final class TooltipArea: NSResponder {
    private weak var view: NSView?
    /// What shows the tooltips, which tests replace.
    var controller = TooltipController.shared
    private let placement: TooltipPlacement
    private let part: (NSPoint) -> TooltipPart?
    private var tracking: NSTrackingArea?
    /// The part under the pointer, while it's over one.
    private var current: TooltipPart?

    /// A tooltip for whichever part of the view is under the pointer, or none
    /// where `part` returns nil.
    ///
    /// - Parameters:
    ///   - edge: The side of the part it goes on while there's room there.
    ///   - alignment: How it lines up along that side.
    ///   - part: The part at a point in the view's coordinates.
    public init(on view: NSView, edge: TooltipEdge = .bottom, alignment: TooltipAlignment = .start, part: @escaping (NSPoint) -> TooltipPart?) {
        self.view = view
        self.placement = TooltipPlacement(edge: edge, alignment: alignment)
        self.part = part
        super.init()
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        view.addTrackingArea(tracking)
        self.tracking = tracking
    }

    /// The same tooltip for all of the view. `tooltip` is read each time the
    /// pointer arrives, so it can follow what the view shows.
    public convenience init(on view: NSView, edge: TooltipEdge = .bottom, alignment: TooltipAlignment = .start, tooltip: @escaping () -> Tooltip?) {
        self.init(on: view, edge: edge, alignment: alignment) { [weak view] _ in
            guard let view, let tooltip = tooltip() else { return nil }
            return TooltipPart(id: 0, rect: view.bounds, tooltip: tooltip)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Looks again at what's under the pointer, for a view whose parts moved
    /// or whose words changed while the pointer stayed.
    public func update() {
        guard let view, let window = view.window, current != nil else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        follow(to: point, refreshing: true)
    }

    /// Stops tracking the pointer, and takes away a tooltip that shows.
    public func remove() {
        if let tracking { view?.removeTrackingArea(tracking) }
        tracking = nil
        leave()
    }

    override public func mouseEntered(with event: NSEvent) { follow(event) }

    override public func mouseMoved(with event: NSEvent) { follow(event) }

    override public func mouseExited(with event: NSEvent) { leave() }

    private func follow(_ event: NSEvent) {
        guard let view else { return }
        follow(to: view.convert(event.locationInWindow, from: nil), refreshing: false)
    }

    private func follow(to point: NSPoint, refreshing: Bool) {
        guard let view, view.bounds.contains(point), let found = part(point) else {
            leave()
            return
        }
        let wasSame = current?.id == found.id
        current = found
        if wasSame {
            if refreshing { controller.refresh(id) }
            return
        }
        controller.hover(TooltipController.Request(
            owner: id,
            part: found.id,
            placement: placement,
            anchor: { [weak self] in self?.anchor },
            tooltip: { [weak self] in self?.current?.tooltip }
        ))
    }

    private func leave() {
        guard current != nil else { return }
        current = nil
        controller.leave(id)
    }

    private var id: AnyHashable { ObjectIdentifier(self) }

    private var anchor: TooltipAnchor? {
        guard let view, let window = view.window, let current else { return nil }
        return TooltipAnchor(rect: window.convertToScreen(view.convert(current.rect, to: nil)), window: window)
    }
}
