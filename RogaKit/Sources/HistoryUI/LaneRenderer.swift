import AppKit
import CommitGraph
import ThemeUI

/// Draws the graph in one row of the commit list: the lines that pass
/// through it and the commit's dot.
///
/// A row's graph is as wide as its own lines, up to `maxColumns`. Lines further
/// right are clipped, and a dot further right is drawn at the edge.
enum LaneRenderer {
    static let spacing: CGFloat = 12
    /// The most columns a row's graph shows.
    static let maxColumns = 10
    private static let dotRadius: CGFloat = 4
    /// The dot of a worktree's row with nothing uncommitted (decision 176).
    private static let smallDotRadius: CGFloat = 2.6
    /// How far a diamond's corners are from its middle. It's a little wider
    /// than the dot, which makes them look the same size, and its corners
    /// leave a gap inside the ring, as the dot does (decision 159).
    static let diamondRadius: CGFloat = 4.5
    /// The ring of a change that carries a conflict (decision 145).
    private static let carriedRadius: CGFloat = 5.4
    /// How far from the middle of a conflict's mark lines stop.
    private static let conflictClearance: CGFloat = 6.5
    /// Small enough to stay clear of the edge of a selected row's fill.
    static let ringRadius: CGFloat = 6
    private static let lineWidth: CGFloat = 1.5
    /// How strong a faded line or dot is, for a commit the checked-out branch is
    /// missing.
    static let fadedOpacity: CGFloat = 0.35
    private static let arrowSize: CGFloat = 3
    /// How far an arrow's tip stops short of the middle of the row, so that it
    /// doesn't touch a line running along the middle and seem to join it.
    private static let arrowClearance: CGFloat = 3
    /// How many dashes a dashed line has in each row, so that they come as evenly
    /// across the rows' edges as within a row.
    private static let dashesPerRow: CGFloat = 4
    /// How much of a dash and the gap after it the dash takes, without its round
    /// ends.
    private static let dashShare: CGFloat = 0.36
    /// How far across a line between the dot and another column the curve's
    /// control point sits. This keeps the line nearly flat at first, so that it
    /// crosses the columns between at a right angle and turns late, however far
    /// it goes. It's the value that fits how Fork draws these lines.
    private static let flatRun: CGFloat = 0.6

    /// How a row's dot is drawn, apart from what happened to its commit.
    enum Dot {
        case filled
        /// A ring, for a row that isn't a commit. Lines start at its edge, so
        /// that it stays empty.
        case hollow
        /// A small one, for a worktree's row with nothing uncommitted.
        case small
        /// None, for a row that only has lines crossing it.
        case none
    }

    /// The width of a graph that shows `columns` columns.
    static func width(columns: Int) -> CGFloat {
        CGFloat(min(columns, maxColumns)) * spacing
    }

    /// Draws `row` in a graph that starts at `x`, in a flipped view of the row's
    /// height.
    ///
    /// - Parameters:
    ///   - dot: How the dot is drawn.
    ///   - isCurrent: Whether a larger ring goes around the dot, for the commit
    ///     `HEAD` is on. Lines stop at the ring, which leaves a gap around the
    ///     dot.
    ///   - ringColor: The ring's color, which is the current branch's, or gray
    ///     for a detached `HEAD` (decision 200).
    ///   - isFaded: Whether the dot is faded, for a commit the checked-out branch
    ///     is missing. Lines that aren't faded stop at its edge, so that they
    ///     don't show through it. Each line says whether it's faded itself.
    ///   - isImmutable: Whether the dot is a diamond, for a jj change jj won't
    ///     rewrite, as `jj log` draws ◆ (decision 159).
    static func draw(
        _ row: LaneLayout.Row,
        at x: CGFloat,
        height: CGFloat,
        dot look: Dot = .filled,
        isCurrent: Bool = false,
        ringColor: NSColor = GitColors.branch(.gray).mark,
        isFaded: Bool = false,
        isImmutable: Bool = false,
        conflict: ConflictMark? = nil
    ) {
        let isConflicted = conflict != nil
        let isHollow = look == .hollow
        guard let context = NSGraphicsContext.current else { return }
        let columns = min(row.width, maxColumns)

        func center(_ column: Int) -> CGFloat {
            x + (CGFloat(column) + 0.5) * spacing
        }
        let middle = height / 2
        let dot = NSPoint(x: center(min(row.column, columns - 1)), y: middle)
        let ring = NSRect(x: dot.x - ringRadius, y: dot.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2)

        let graph = NSRect(x: x, y: 0, width: width(columns: columns), height: height)
        let circle = NSRect(x: dot.x - dotRadius, y: dot.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
        let isDiamond = isImmutable && !isHollow
        // The dot's own shape, which lines stop at when it's faded.
        let mark = isDiamond ? diamond(around: dot) : NSBezierPath(ovalIn: circle)

        func drawLine(_ line: LaneLayout.Line) {
            let path = linePath()
            let start: NSPoint = switch line.top {
            case .column(let column): NSPoint(x: center(column), y: 0)
            case .commit: isHollow ? NSPoint(x: dot.x, y: dot.y + dotRadius) : dot
            case .cut(let column): NSPoint(x: center(column), y: middle + arrowClearance)
            }
            let end: NSPoint = switch line.bottom {
            case .column(let column): NSPoint(x: center(column), y: height)
            case .commit: dot
            case .cut(let column): NSPoint(x: center(column), y: middle - arrowClearance)
            }
            path.move(to: start)
            if start.x == end.x {
                path.line(to: end)
            } else if case .commit = line.top {
                // Leave the dot sideways, and turn down into the column by the
                // row's bottom edge.
                let flat = start.x + (end.x - start.x) * flatRun
                path.curve(to: end, controlPoint1: NSPoint(x: flat, y: start.y), controlPoint2: NSPoint(x: end.x, y: start.y))
            } else if case .commit = line.bottom {
                // The same curve the other way, arriving at the dot sideways.
                let flat = end.x + (start.x - end.x) * flatRun
                path.curve(to: end, controlPoint1: NSPoint(x: start.x, y: end.y), controlPoint2: NSPoint(x: flat, y: end.y))
            } else {
                // A lane moving over, away from any dot, leaves and arrives
                // straight up and down, curving between.
                let turn = (start.y + end.y) / 2
                path.curve(to: end, controlPoint1: NSPoint(x: start.x, y: turn), controlPoint2: NSPoint(x: end.x, y: turn))
            }
            if line.isDashed { dash(path, of: line, height: height) }
            // A cut line ends in an arrow pointing the way it goes on. It's never
            // dashed, so that it stays an arrow.
            let arrow = line.isDashed ? linePath() : path
            if case .cut = line.bottom {
                arrow.move(to: NSPoint(x: end.x - arrowSize, y: end.y - arrowSize))
                arrow.line(to: end)
                arrow.line(to: NSPoint(x: end.x + arrowSize, y: end.y - arrowSize))
            }
            if case .cut = line.top {
                arrow.move(to: NSPoint(x: start.x - arrowSize, y: start.y + arrowSize))
                arrow.line(to: start)
                arrow.line(to: NSPoint(x: start.x + arrowSize, y: start.y + arrowSize))
            }
            color(line.color).setStroke()
            path.stroke()
            if line.isDashed { arrow.stroke() }
        }

        /// Draws some of the lines. Only the lines are clipped to the graph,
        /// because a ring in the first or last column reaches a little past it.
        func drawLines(_ lines: [LaneLayout.Line], clearOf hole: NSBezierPath?) {
            context.saveGraphicsState()
            graph.clip()
            if let hole {
                let outside = NSBezierPath(rect: graph)
                outside.append(hole)
                outside.windingRule = .evenOdd
                outside.addClip()
            }
            for line in lines { drawLine(line) }
            context.restoreGraphicsState()
        }

        func cross(arm: CGFloat, width: CGFloat) {
            let cross = NSBezierPath()
            cross.move(to: NSPoint(x: dot.x - arm, y: dot.y - arm))
            cross.line(to: NSPoint(x: dot.x + arm, y: dot.y + arm))
            cross.move(to: NSPoint(x: dot.x - arm, y: dot.y + arm))
            cross.line(to: NSPoint(x: dot.x + arm, y: dot.y - arm))
            cross.lineWidth = width
            cross.lineCapStyle = .round
            GitColors.red.setStroke()
            cross.stroke()
        }

        func drawDot() {
            if look == .none { return }
            if conflict?.isRing == true {
                // A change that carries a conflict from the one where it
                // starts: a red ring with a small cross in it (decision 145).
                let ring = NSBezierPath(ovalIn: NSRect(x: dot.x - carriedRadius, y: dot.y - carriedRadius, width: carriedRadius * 2, height: carriedRadius * 2))
                ring.lineWidth = 1.6
                GitColors.red.setStroke()
                ring.stroke()
                cross(arm: 2.2, width: 1.7)
            } else if isConflicted {
                // A red cross a little wider than the dot, for a conflicted jj
                // change, or where a conflict starts (decision 145).
                cross(arm: 3.6, width: 2.2)
            } else if isHollow {
                stroke(circle.insetBy(dx: lineWidth / 2, dy: lineWidth / 2), color: color(row.color))
            } else if look == .small {
                color(row.color).setFill()
                let inset = dotRadius - smallDotRadius
                NSBezierPath(ovalIn: circle.insetBy(dx: inset, dy: inset)).fill()
            } else {
                color(row.color).setFill()
                mark.fill()
            }
        }

        // The faded lines and dot go in one layer, which is faded as a whole,
        // so that a line doesn't show through the dot it ends at. Lines at full
        // strength cross over them.
        let fadedLines = row.lines.filter(\.isFaded)
        if isFaded || !fadedLines.isEmpty {
            context.saveGraphicsState()
            context.cgContext.setAlpha(fadedOpacity)
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            drawLines(fadedLines, clearOf: isCurrent ? NSBezierPath(ovalIn: ring) : nil)
            if isFaded { drawDot() }
            context.cgContext.endTransparencyLayer()
            context.restoreGraphicsState()
        }
        // A conflict's mark clears the lines around it, as a ring does.
        let clearance = NSRect(x: dot.x - conflictClearance, y: dot.y - conflictClearance, width: conflictClearance * 2, height: conflictClearance * 2)
        let hole: NSBezierPath? = if isCurrent {
            NSBezierPath(ovalIn: ring)
        } else if isConflicted {
            NSBezierPath(ovalIn: clearance)
        } else if isFaded {
            mark
        } else {
            nil
        }
        drawLines(row.lines.filter { !$0.isFaded }, clearOf: hole)
        if !isFaded { drawDot() }
        if isCurrent {
            stroke(ring, color: ringColor)
        }
    }

    private static func linePath() -> NSBezierPath {
        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// Dashes a line, with the middle of a dash on each edge of the row it
    /// crosses, where the next row's part of it goes on with the other half.
    private static func dash(_ path: NSBezierPath, of line: LaneLayout.Line, height: CGFloat) {
        var period = height / dashesPerRow
        let length = length(of: path)
        guard length > 0 else { return }
        var phase: CGFloat = 0
        switch (line.top, line.bottom) {
        case (.column, .column):
            // A line that moves over is longer than the row is tall, so its
            // dashes are stretched to come out even.
            period = length / (length / period).rounded()
        case (_, .column):
            // Measured up from the row's bottom edge.
            phase = period - length.truncatingRemainder(dividingBy: period)
        default:
            break
        }
        let dash = period * dashShare
        path.setLineDash([dash, period - dash], count: 2, phase: phase + dash / 2)
    }

    private static func length(of path: NSBezierPath) -> CGFloat {
        let flat = path.flattened
        var length: CGFloat = 0
        var last = NSPoint.zero
        for index in 0..<flat.elementCount {
            var point = NSPoint.zero
            switch flat.element(at: index, associatedPoints: &point) {
            case .moveTo: last = point
            case .lineTo:
                length += hypot(point.x - last.x, point.y - last.y)
                last = point
            default: break
            }
        }
        return length
    }

    /// A square on its corner, as `jj log`'s ◆.
    private static func diamond(around middle: NSPoint) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: middle.x, y: middle.y - diamondRadius))
        path.line(to: NSPoint(x: middle.x + diamondRadius, y: middle.y))
        path.line(to: NSPoint(x: middle.x, y: middle.y + diamondRadius))
        path.line(to: NSPoint(x: middle.x - diamondRadius, y: middle.y))
        path.close()
        return path
    }

    private static func stroke(_ oval: NSRect, color: NSColor) {
        let path = NSBezierPath(ovalIn: oval)
        path.lineWidth = lineWidth
        color.setStroke()
        path.stroke()
    }

    private static func color(_ lane: Int) -> NSColor {
        GitColors.lanes[lane % GitColors.lanes.count]
    }
}
