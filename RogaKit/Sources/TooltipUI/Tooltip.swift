import Foundation

/// What a tooltip says: a title, the shortcut for what the view does after
/// it, and more lines under it.
///
/// Text is shown as it's written unless the tooltip is made with
/// `init(markdown:shortcut:detail:)`, because branch names and paths often
/// have underscores and asterisks in them that Markdown would read as
/// styling.
public struct Tooltip: Equatable, Sendable {
    /// The first line.
    public var title: AttributedString
    /// The shortcut for what the view does, such as ⌘ S, in dimmer ink after
    /// the title.
    public var shortcut: String?
    /// More lines under the title, in dimmer ink.
    public var detail: AttributedString?

    public init(title: AttributedString, shortcut: String? = nil, detail: AttributedString? = nil) {
        self.title = title
        self.shortcut = shortcut
        self.detail = detail
    }

    /// A tooltip whose text is shown as it is.
    public init(_ title: String, shortcut: String? = nil, detail: String? = nil) {
        self.init(title: AttributedString(title), shortcut: shortcut, detail: detail.map(AttributedString.init))
    }

    /// A tooltip whose text can have **bold**, *italics* and `code` in it,
    /// written in Markdown. Text that isn't valid Markdown is shown as it is.
    public init(markdown title: String, shortcut: String? = nil, detail: String? = nil) {
        self.init(title: Self.parse(title), shortcut: shortcut, detail: detail.map(Self.parse))
    }

    /// A tooltip from text that used to be a `help` string: its first line is
    /// the title, and any lines after it are the detail.
    public init(lines text: String) {
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let detail = lines.count > 1 ? String(lines[1]) : nil
        self.init(String(lines[0]), detail: detail?.isEmpty == true ? nil : detail)
    }

    /// What VoiceOver reads, as the view's help: the title with its shortcut
    /// in parentheses, as Roga's help strings wrote it, then the detail on
    /// the next line.
    public var plainText: String {
        var first = String(title.characters)
        if let shortcut { first += " (\(shortcut))" }
        guard let detail else { return first }
        return first + "\n" + String(detail.characters)
    }

    private static func parse(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Where a tooltip goes by the view it explains: the side it's on while
/// there's room there, and how it lines up along that side. Without room, it
/// goes on the opposite side.
public struct TooltipPlacement: Equatable, Sendable {
    public var edge: TooltipEdge
    public var alignment: TooltipAlignment

    public init(edge: TooltipEdge = .bottom, alignment: TooltipAlignment = .start) {
        self.edge = edge
        self.alignment = alignment
    }

    /// Under the view, lined up with its leading edge, where the pointer,
    /// which points up and to the left, covers none of it.
    public static let standard = TooltipPlacement()
}

/// The side of the view a tooltip goes on.
public enum TooltipEdge: Equatable, Sendable {
    /// Under the view, which is where tooltips go unless a view asks for
    /// another side.
    case bottom
    /// Over the view, for one near the bottom of the window.
    case top
    /// Left of the view.
    case leading
    /// Right of the view, for one in a list, so that the rows under it stay in
    /// sight.
    case trailing
}

/// How a tooltip lines up along the side of the view it's on.
public enum TooltipAlignment: Equatable, Sendable {
    /// With the view's leading edge, under or over it, or with its top beside
    /// it.
    case start
    /// Centered on the view.
    case center
}
