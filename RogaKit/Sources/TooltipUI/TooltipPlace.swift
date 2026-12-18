import CoreGraphics

/// Where a tooltip goes on the screen: by the view it explains, on the side
/// it asks for while there's room there and on the opposite side without,
/// lined up as it asks, and moved in from the screen's edges.
///
/// Every rectangle is in screen coordinates, where y grows upward.
struct TooltipPlace: Equatable {
    /// The tooltip, without the room for its shadow.
    var frame: CGRect
    /// The side of the view it ended up on.
    var edge: TooltipEdge
}

extension TooltipPlace {
    /// - Parameters:
    ///   - size: The tooltip's size, without the room for its shadow.
    ///   - anchor: The view it explains.
    ///   - screen: The part of the screen that the menu bar and the Dock leave.
    init(of size: CGSize, by anchor: CGRect, _ placement: TooltipPlacement, on screen: CGRect, gap: CGFloat = TooltipMetrics.gap, margin: CGFloat = TooltipMetrics.screenMargin) {
        func room(_ edge: TooltipEdge) -> CGFloat {
            switch edge {
            case .top: screen.maxY - margin - (anchor.maxY + gap)
            case .bottom: (anchor.minY - gap) - (screen.minY + margin)
            case .leading: (anchor.minX - gap) - (screen.minX + margin)
            case .trailing: screen.maxX - margin - (anchor.maxX + gap)
            }
        }
        let wanted = placement.edge
        let other = wanted.opposite
        let needed = wanted.isVertical ? size.height : size.width
        let fits = room(wanted) >= needed
        // With room on neither side, it goes where there's more.
        let edge = fits || (room(other) < needed && room(wanted) >= room(other)) ? wanted : other

        var origin = CGPoint.zero
        switch edge {
        case .top: origin.y = anchor.maxY + gap
        case .bottom: origin.y = anchor.minY - gap - size.height
        case .leading: origin.x = anchor.minX - gap - size.width
        case .trailing: origin.x = anchor.maxX + gap
        }
        if edge.isVertical {
            origin.x = placement.alignment == .start ? anchor.minX : anchor.midX - size.width / 2
        } else {
            origin.y = placement.alignment == .start ? anchor.maxY - size.height : anchor.midY - size.height / 2
        }
        origin.x = Self.clamp(origin.x, from: screen.minX + margin, to: screen.maxX - margin - size.width)
        origin.y = Self.clamp(origin.y, from: screen.minY + margin, to: screen.maxY - margin - size.height)
        frame = CGRect(x: origin.x.rounded(), y: origin.y.rounded(), width: size.width, height: size.height)
        self.edge = edge
    }

    /// Keeps a value between two bounds, and at the lower one when there's
    /// no room between them. Across the screen, that keeps the tooltip's
    /// first words in sight.
    private static func clamp(_ value: CGFloat, from lower: CGFloat, to upper: CGFloat) -> CGFloat {
        max(lower, min(value, upper))
    }
}

extension TooltipEdge {
    var opposite: TooltipEdge {
        switch self {
        case .top: .bottom
        case .bottom: .top
        case .leading: .trailing
        case .trailing: .leading
        }
    }

    /// Whether the tooltip goes over or under the view, rather than beside it.
    var isVertical: Bool { self == .top || self == .bottom }
}
