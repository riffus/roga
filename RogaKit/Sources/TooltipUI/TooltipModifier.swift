import AppKit
import SwiftUI

extension View {
    /// Shows Roga's tooltip for the view while the pointer rests on it, in
    /// place of `help`. Its first line is the title and any lines after it
    /// are the detail, so a `help` string can move over as it is. VoiceOver
    /// reads it as the view's help, as it does `help`'s.
    ///
    /// Nil or empty text shows nothing.
    ///
    /// - Parameters:
    ///   - edge: The side of the view it goes on while there's room there.
    ///   - alignment: How it lines up along that side.
    public func tooltip(_ text: String?, edge: TooltipEdge = .bottom, alignment: TooltipAlignment = .start) -> some View {
        tooltip(text.flatMap { $0.isEmpty ? nil : Tooltip(lines: $0) }, edge: edge, alignment: alignment)
    }

    /// Shows a tooltip with a shortcut, more lines or styled words for the
    /// view while the pointer rests on it, in place of `help`. Nil shows
    /// nothing.
    ///
    /// - Parameters:
    ///   - edge: The side of the view it goes on while there's room there.
    ///   - alignment: How it lines up along that side.
    public func tooltip(_ tooltip: Tooltip?, edge: TooltipEdge = .bottom, alignment: TooltipAlignment = .start) -> some View {
        modifier(TooltipModifier(tooltip: tooltip, placement: TooltipPlacement(edge: edge, alignment: alignment)))
    }
}

/// Asks for a view's tooltip while the pointer is over it.
///
/// It costs a hover handler, as `help` costs a tooltip area. Only while the
/// pointer is over the view does it add a small AppKit view behind it, which
/// says where the view is on the screen as its tooltip shows.
private struct TooltipModifier: ViewModifier {
    let tooltip: Tooltip?
    let placement: TooltipPlacement
    /// What tells this view's tooltip from another's.
    @Namespace private var owner
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovering = hovering
                if !hovering { TooltipController.shared.leave(owner) }
            }
            .background {
                if isHovering, let tooltip {
                    TooltipAnchorRepresentable(owner: owner, tooltip: tooltip, placement: placement)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            // An empty hint would hide one the view has inside, so a view
            // without a tooltip sets none.
            .accessibilityHint(Text(verbatim: tooltip?.plainText ?? ""), isEnabled: tooltip != nil)
    }
}

private struct TooltipAnchorRepresentable: NSViewRepresentable {
    let owner: Namespace.ID
    let tooltip: Tooltip
    let placement: TooltipPlacement

    func makeNSView(context: Context) -> TooltipAnchorView {
        TooltipAnchorView(owner: owner, tooltip: tooltip, placement: placement)
    }

    func updateNSView(_ view: TooltipAnchorView, context: Context) {
        view.placement = placement
        guard view.tooltip != tooltip else { return }
        view.tooltip = tooltip
        TooltipController.shared.refresh(owner)
    }

    /// The view going, as the pointer leaves or the view leaves the window,
    /// takes its tooltip away.
    static func dismantleNSView(_ view: TooltipAnchorView, coordinator: ()) {
        TooltipController.shared.leave(view.owner)
    }
}

/// The view behind a view under the pointer, which asks for its tooltip
/// once it's in the window and says where it is.
final class TooltipAnchorView: NSView {
    let owner: Namespace.ID
    var tooltip: Tooltip
    var placement: TooltipPlacement

    init(owner: Namespace.ID, tooltip: Tooltip, placement: TooltipPlacement) {
        self.owner = owner
        self.tooltip = tooltip
        self.placement = placement
        super.init(frame: .zero)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Clicks and the pointer go to the view in front of it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            TooltipController.shared.leave(owner)
            return
        }
        TooltipController.shared.hover(TooltipController.Request(
            owner: owner,
            placement: placement,
            anchor: { [weak self] in self?.anchor },
            tooltip: { [weak self] in self?.tooltip }
        ))
    }

    /// Where the view is on the screen.
    var anchor: TooltipAnchor? {
        guard let window else { return nil }
        return TooltipAnchor(rect: window.convertToScreen(convert(bounds, to: nil)), window: window)
    }
}
