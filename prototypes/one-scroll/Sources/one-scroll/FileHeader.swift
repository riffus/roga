import AppKit
import ThemeUI

/// A file's row: its check, its chevron, its name and its counts. It draws all
/// of them itself, because a window of folded files has 20 of these.
final class FileHeader: NSView {
    static let height: CGFloat = 36

    var toggle: () -> Void = {}
    var stage: () -> Void = {}

    struct Content: Equatable {
        var path = ""
        var letter: Character = "M"
        var added = 0
        var removed = 0
        var isOpen = false
        var isStaged = false
    }

    var content = Content() {
        didSet { if content != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        convert(event.locationInWindow, from: nil).x < 34 ? stage() : toggle()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill(using: .sourceOver)
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(using: .sourceOver)

        let box = NSBezierPath(roundedRect: NSRect(x: 13.5, y: 10.5, width: 15, height: 15), xRadius: 4, yRadius: 4)
        if content.isStaged {
            NSColor.labelColor.setFill()
            box.fill()
            let check = NSBezierPath()
            check.move(to: NSPoint(x: 17, y: 18))
            check.line(to: NSPoint(x: 20, y: 21))
            check.line(to: NSPoint(x: 25.5, y: 15))
            check.lineWidth = 1.6
            NSColor.windowBackgroundColor.setStroke()
            check.stroke()
        } else {
            NSColor.textBackgroundColor.setFill()
            box.fill()
            NSColor.tertiaryLabelColor.setStroke()
            box.stroke()
        }

        let chevron = NSBezierPath()
        if content.isOpen {
            chevron.move(to: NSPoint(x: 40, y: 16)); chevron.line(to: NSPoint(x: 44, y: 20)); chevron.line(to: NSPoint(x: 48, y: 16))
        } else {
            chevron.move(to: NSPoint(x: 42, y: 14)); chevron.line(to: NSPoint(x: 46, y: 18)); chevron.line(to: NSPoint(x: 42, y: 22))
        }
        chevron.lineWidth = 1.2
        NSColor.secondaryLabelColor.setStroke()
        chevron.stroke()

        let colors = ColorTheme.current.colors
        let color = switch content.letter {
        case "A": colors.added.color
        case "D": colors.removed.color
        case "R": colors.moved.color
        default: NSColor.systemOrange
        }
        let font = NSFont.systemFont(ofSize: 13)
        func text(_ string: String, _ color: NSColor, _ font: NSFont) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        }
        text(String(content.letter), color, .monospacedSystemFont(ofSize: 11, weight: .semibold)).draw(at: NSPoint(x: 58, y: 11))
        var x: CGFloat = 76
        let name = text((content.path as NSString).lastPathComponent, .labelColor, .systemFont(ofSize: 13, weight: .medium))
        name.draw(at: NSPoint(x: x, y: 10))
        x += name.size().width + 8

        let counts = NSMutableAttributedString()
        let digits = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        if content.added > 0 { counts.append(text("+\(content.added.formatted()) ", colors.added.color, digits)) }
        if content.removed > 0 { counts.append(text("−\(content.removed.formatted())", colors.removed.color, digits)) }
        let right = bounds.maxX - 14 - counts.size().width
        counts.draw(at: NSPoint(x: right, y: 10))

        let folder = NSMutableAttributedString(attributedString: text((content.path as NSString).deletingLastPathComponent, .secondaryLabelColor, font))
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        folder.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: folder.length))
        folder.draw(in: NSRect(x: x, y: 10, width: max(0, right - x - 12), height: 18))
    }
}
