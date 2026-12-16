import AppKit
import ThemeUI

/// The band that starts a hunk: a little space that sets it apart from the hunk
/// above, then the hunk's header over a thin line, with room for buttons of the
/// usual small size on the right.
///
/// It takes two rows, because every row of a diff is the same height, which is how
/// a position in the view becomes a row. Its rows are empty in the text, as a
/// conflict's band's are, and the layout manager draws the header in them, so
/// copying lines across hunks doesn't pick up git's `@@` lines.
nonisolated struct HunkBand: Sendable, Hashable {
    static let rowCount = 2

    /// The band's first row.
    var row: Int
    /// The index of the hunk's header among the patch's lines, which is how the
    /// commands for a hunk name it.
    var line: Int
    /// What the band says: the header as git prints it, or with a gap, only where
    /// in the file the hunk is.
    var label: String
    /// What the patch leaves out before the hunk, for a band that says that
    /// rather than git's header.
    var gap: Gap?

    /// The unmodified lines before a hunk (decision 189).
    struct Gap: Sendable, Hashable {
        /// Which hunk, from 0.
        var hunk: Int
        var count: Int
        /// Whether they show, right under the band.
        var isOpen: Bool

        var words: String {
            if count == 0 { return hunk == 0 ? "Start of file" : "" }
            return count == 1 ? "1 unmodified line" : "\(count.formatted()) unmodified lines"
        }
    }

    /// The space above the band's line, about a quarter of its two rows: 8 points
    /// in the usual code font. It gives way in the smallest fonts, so that what's
    /// left still fits a button.
    static func gap(lineHeight: CGFloat) -> CGFloat {
        let height = lineHeight * CGFloat(rowCount)
        return max(0, min((height * 0.24).rounded(), height - 24))
    }

    /// Where the header and the buttons go, from the top of the band's first row:
    /// below the gap, down to the line at the bottom.
    static func content(lineHeight: CGFloat) -> (top: CGFloat, height: CGFloat) {
        let gap = gap(lineHeight: lineHeight)
        return (gap, lineHeight * CGFloat(rowCount) - gap)
    }

    /// The same for this band. One that says what's left out is filled rather
    /// than ended by a line, and the fill has a little space over and under it.
    /// At the top of a file it starts right under the file's row.
    func content(lineHeight: CGFloat) -> (top: CGFloat, height: CGFloat) {
        guard gap != nil else { return Self.content(lineHeight: lineHeight) }
        let top = row == 0 ? -Self.aroundFill : Self.aroundFill
        return (top, lineHeight * CGFloat(Self.rowCount) - Self.aroundFill - top)
    }

    /// The space over and under a band's fill, which is as much as there is over
    /// the text.
    static let aroundFill: CGFloat = 4

    /// How tall a button on the band is: as tall as a small button elsewhere,
    /// unless the band is too thin for that.
    static func buttonHeight(lineHeight: CGFloat) -> CGFloat {
        min(22, content(lineHeight: lineHeight).height - 2)
    }

    /// Where the band's words go, from the top of its first row: a box one row
    /// tall, so that they sit on a baseline as a row's text does, centered under
    /// the gap and rounded up the view rather than down, which lines them up with
    /// the words on the band's buttons.
    static func headingTop(lineHeight: CGFloat) -> CGFloat {
        headingTop(in: content(lineHeight: lineHeight), lineHeight: lineHeight)
    }

    func headingTop(lineHeight: CGFloat) -> CGFloat {
        Self.headingTop(in: content(lineHeight: lineHeight), lineHeight: lineHeight)
    }

    private static func headingTop(in content: (top: CGFloat, height: CGFloat), lineHeight: CGFloat) -> CGFloat {
        (content.top + (content.height - lineHeight) / 2).rounded(.down)
    }
}

/// The hunks' headers, in bold, over the gutter and the text from the view's left
/// edge, so that each reads as the heading of its hunk and stays put as the text
/// scrolls sideways. It lets every click through to the text under it, where a
/// right-click on a band has its menu.
final class HunkHeaders: NSView {
    struct Header: Equatable {
        var label: String
        /// What the patch leaves out before the hunk, which goes before the label.
        var gap: HunkBand.Gap?
        /// Whether the pointer is on the band, where a press opens the gap.
        var isHovering = false
        /// Where it's drawn, which ends before the band's buttons while they show.
        var box: NSRect
        /// What's filled behind a gap's words, as wide as the view.
        var fill: NSRect?
        /// Whether it's the new side of a change without its old side, which has
        /// the words.
        var isBlank = false
    }

    var headers: [Header] = [] {
        didSet {
            if headers != oldValue { needsDisplay = true }
        }
    }

    /// The metrics of the document showing, which the headers are drawn in.
    var metrics: DiffMetrics = .current {
        didSet {
            if metrics !== oldValue { needsDisplay = true }
        }
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let paragraph = metrics.paragraph.mutableCopy() as! NSMutableParagraphStyle
        paragraph.lineBreakMode = .byTruncatingTail
        DiffStyle.gapBackground.setFill()
        for header in headers {
            if let fill = header.fill, fill.intersects(dirtyRect) { fill.fill(using: .sourceOver) }
        }
        for header in headers where header.box.intersects(dirtyRect) && header.box.width > 0 && !header.isBlank {
            if let gap = header.gap {
                draw(gap, of: header, in: paragraph)
                continue
            }
            NSAttributedString(string: header.label, attributes: [
                .font: metrics.boldFont,
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph,
            ]).draw(with: header.box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }

    /// The width that the chevrons take before a gap's words.
    private static let chevronRoom: CGFloat = 20

    /// Draws how many unmodified lines there are, in the system's font, and then
    /// where in the file the hunk is, in the code's.
    private func draw(_ gap: HunkBand.Gap, of header: Header, in paragraph: NSParagraphStyle) {
        let color = header.isHovering && gap.count > 0 ? NSColor.labelColor : .secondaryLabelColor
        var left = header.box.minX
        if gap.count > 0 {
            drawChevrons(at: NSPoint(x: left + 5, y: header.box.midY), pointOut: !gap.isOpen, color: color)
            left += Self.chevronRoom
        }
        let font = NSFont.systemFont(ofSize: min(CGFloat(metrics.codeFont.size), 13))
        let words = NSMutableAttributedString(string: gap.words, attributes: [.font: font, .foregroundColor: color])
        if !header.label.isEmpty {
            words.append(NSAttributedString(string: "   " + header.label, attributes: [.font: metrics.font, .foregroundColor: NSColor.secondaryLabelColor]))
        }
        let line = NSMutableParagraphStyle()
        line.lineBreakMode = .byTruncatingTail
        words.addAttribute(.paragraphStyle, value: line, range: NSRange(location: 0, length: words.length))
        let height = words.size().height
        let box = NSRect(x: left, y: (header.box.midY - height / 2).rounded(), width: max(0, header.box.maxX - left), height: height)
        words.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Two small chevrons, pointing away from each other while there's
    /// something to open, and at each other once it's open.
    private func drawChevrons(at center: NSPoint, pointOut: Bool, color: NSColor) {
        let path = NSBezierPath()
        for direction in [CGFloat(-1), 1] {
            let tip = center.y + direction * (pointOut ? 5 : 1.5)
            let base = center.y + direction * (pointOut ? 2 : 4.5)
            path.move(to: NSPoint(x: center.x - 3, y: base))
            path.line(to: NSPoint(x: center.x, y: tip))
            path.line(to: NSPoint(x: center.x + 3, y: base))
        }
        path.lineWidth = 1.2
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
}
