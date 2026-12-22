import AppKit
import GitCore
import IconUI

/// What someone asked to do about one of a file's conflicts, by its index
/// (decision 203).
nonisolated public enum ConflictRequest: Sendable, Hashable {
    /// Check a version, or uncheck it.
    case toggle(Int, ConflictVersionID)
    /// Check both sides.
    case keepBoth(Int)
    /// Turn the order of the two sides around.
    case swap(Int)
    /// Start writing lines, from both sides or from what's kept.
    case edit(Int)
    /// Make room for the lines being written, which there are more or fewer of.
    case resizeDraft(Int)
    /// Keep the lines that were written.
    case keepDraft(Int)
    /// Stop writing lines, without keeping them.
    case cancelDraft(Int)
    /// Ask the agent what it would keep.
    case askAgent(Int)
    /// Stop the agent that's working on it.
    case stopAgent(Int)
    /// Make it the one the keys act on.
    case makeCurrent(Int)

    /// Which conflict it's about.
    public var conflict: Int {
        switch self {
        case .toggle(let conflict, _), .keepBoth(let conflict), .swap(let conflict), .edit(let conflict), .resizeDraft(let conflict),
             .keepDraft(let conflict), .cancelDraft(let conflict), .askAgent(let conflict), .stopAgent(let conflict), .makeCurrent(let conflict): conflict
        }
    }
}

/// What a file's cards show that isn't in its text, so that it can change without
/// the text being built again: which card the keys act on, and how the agent is
/// getting on.
public struct ConflictStatus: Equatable {
    /// The button that asks an agent, such as `Ask Claude` after its icon.
    public struct Agent: Equatable {
        public var title: String
        public var icon: Icon?
        public var help: String

        public init(title: String, icon: Icon?, help: String) {
            self.title = title
            self.icon = icon
            self.help = help
        }
    }

    /// What an agent said about a conflict that it has no lines for.
    public struct Note: Equatable {
        public var words: String
        public var icon: Icon?
        /// Whether it can be asked again, as after it couldn't be reached.
        public var canAskAgain: Bool

        public init(words: String, icon: Icon?, canAskAgain: Bool = false) {
            self.words = words
            self.icon = icon
            self.canAskAgain = canAskAgain
        }
    }

    /// The conflict the keys act on.
    public var current: Int?
    /// The agent that can be asked, if there is one.
    public var agent: Agent?
    /// The conflicts an agent is working on, and what each card says meanwhile.
    public var working: [Int: String] = [:]
    public var notes: [Int: Note] = [:]

    public init() {}
}

/// A conflict's card, over the gutter and the text (decision 203). Its versions'
/// lines are the text under it, so that they scroll sideways and can be selected
/// and found. This draws everything else: the edge, each version's name and check,
/// the foot with its buttons, and the panel's color around the card, which the
/// text under it goes behind as it scrolls.
///
/// A whole version is its check's button. The parts of it that aren't text come
/// here, and `DiffTextView` says when someone clicked the text without selecting
/// any.
final class ConflictCardView: NSView {
    private(set) var layoutOfCard: ConflictCardLayout
    private var sides: ConflictSides
    private var metrics: DiffMetrics
    private var status = ConflictStatus()
    private var canResolve = true

    /// Sends what someone asked for.
    var send: ((ConflictRequest) -> Void)?
    /// Makes what goes around a card, and at its foot, while an agent works on it.
    var makeOutline: (() -> NSView)?
    var makeAgentMark: (() -> NSView)?
    /// What scrolls when the pointer scrolls over the card.
    weak var scrollTarget: NSScrollView?
    /// Gives the keyboard back once the lines are written.
    var giveBackKeyboard: (() -> Void)?
    /// Scrolls to a part of the card, or to the line of it when the part is taller than
    /// the view.
    var bringIntoView: ((_ part: NSRect, _ line: NSRect) -> Void)?

    /// How wide the line numbers are, which a version's lines start after.
    var textStart: CGFloat = 0 {
        didSet { if textStart != oldValue { needsLayout = true } }
    }
    /// How much of the right edge a scroller covers.
    var covered: CGFloat = 0 {
        didSet { if covered != oldValue { needsLayout = true } }
    }

    /// The version under the pointer, whose check fills with pale orange.
    private var hovered: ConflictVersionID? {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }
    private var pressed: ConflictVersionID?

    private var buttons: [ConflictCardButton] = []
    private var outline: NSView?
    private var agentMark: NSView?
    private(set) var editor: ConflictDraftView?
    private var versionElements: [ConflictVersionElement] = []

    private static let padding: CGFloat = 12
    private static let footPadding: CGFloat = 7
    private static let checkSize: CGFloat = 16
    private static let gap: CGFloat = 8
    private static let fontSize: CGFloat = 12

    init(_ layout: ConflictCardLayout, sides: ConflictSides, metrics: DiffMetrics) {
        layoutOfCard = layout
        self.sides = sides
        self.metrics = metrics
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Conflict \(layout.conflict + 1)")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Cards aren't loaded from files")
    }

    override var isFlipped: Bool { true }

    /// How tall the card and its margins are.
    var height: CGFloat { CGFloat(layoutOfCard.rows.count) * metrics.lineHeight }

    func show(_ layout: ConflictCardLayout, sides: ConflictSides, metrics: DiffMetrics, status: ConflictStatus, canResolve: Bool) {
        guard layout != layoutOfCard || sides != self.sides || metrics !== self.metrics || status != self.status || canResolve != self.canResolve || buttons.isEmpty else { return }
        layoutOfCard = layout
        self.sides = sides
        self.metrics = metrics
        self.status = status
        self.canResolve = canResolve
        makeParts()
        needsLayout = true
        needsDisplay = true
    }

    // MARK: Parts

    private var conflict: Int { layoutOfCard.conflict }
    private var card: ConflictCard { layoutOfCard.card }
    private var isWorking: Bool { status.working[conflict] != nil }
    private var note: ConflictStatus.Note? { card.isResolved || isWorking || card.draft != nil ? nil : status.notes[conflict] }

    /// The buttons at the foot's end, and Swap, which is after what the foot says.
    private var wantedButtons: [ConflictCardButton.Kind] {
        guard layoutOfCard.hasFoot, canResolve else { return [] }
        if card.draft != nil { return [.cancel, .keepDraft] }
        if isWorking { return [.stop] }
        var kinds: [ConflictCardButton.Kind] = []
        if card.kept == .both || card.kept == .bothTheirsFirst { kinds.append(.swap) }
        guard !card.isWholeFile else { return kinds }
        kinds.append(card.kept == .own ? .edit : .writeOwn)
        if status.agent != nil, card.suggestion == nil, status.notes[conflict].map(\.canAskAgain) ?? true { kinds.append(.ask) }
        return kinds
    }

    private func makeParts() {
        let kinds = wantedButtons
        if kinds != buttons.map(\.kind) {
            buttons.forEach { $0.removeFromSuperview() }
            buttons = kinds.map { kind in
                let button = ConflictCardButton(kind)
                button.target = self
                button.action = #selector(buttonPressed)
                addSubview(button)
                return button
            }
        }
        for button in buttons { button.show(status.agent) }

        if isWorking, outline == nil, let made = makeOutline?() {
            addSubview(made)
            outline = made
        } else if !isWorking {
            outline?.removeFromSuperview()
            outline = nil
        }
        if isWorking, agentMark == nil, let made = makeAgentMark?() {
            addSubview(made)
            agentMark = made
        } else if !isWorking {
            agentMark?.removeFromSuperview()
            agentMark = nil
        }

        if let draft = card.draft {
            if editor?.draft !== draft {
                editor?.removeFromSuperview()
                let made = ConflictDraftView(draft, metrics: metrics)
                made.changedLines = { [weak self] in self.map { $0.send?(.resizeDraft($0.conflict)) } }
                made.finished = { [weak self] keeps in self?.finishDraft(keeps: keeps) }
                made.movedCaret = { [weak self] in self?.showCaret() }
                addSubview(made)
                editor = made
                // The card may still be on its way into the window.
                Task { [weak self, weak made] in
                    guard let made, let window = made.window else { return }
                    window.makeFirstResponder(made.textView)
                    self?.showCaret()
                }
            }
            editor?.metrics = metrics
        } else {
            editor?.removeFromSuperview()
            editor = nil
        }

        toolTip = nil
        versionElements = layoutOfCard.versions.map { version in
            let element = ConflictVersionElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilityLabel(version.keepTitle)
            element.setAccessibilityHelp([version.name, version.detail].filter { !$0.isEmpty }.joined(separator: ", "))
            element.setAccessibilityValue(version.isKept ? 1 : 0)
            element.setAccessibilityEnabled(canResolve)
            element.press = { [weak self] in self?.toggle(version.id) }
            return element
        }
    }

    override func accessibilityChildren() -> [Any]? {
        for (index, element) in versionElements.enumerated() {
            let frame = layoutOfCard.frame(of: index, lineHeight: metrics.lineHeight)
            let box = NSRect(x: cardFrame.minX, y: frame.top, width: cardFrame.width, height: frame.bottom - frame.top)
            element.setAccessibilityFrame(window.map { $0.convertToScreen(convert(box, to: nil)) } ?? .zero)
        }
        return versionElements + (editor.map { [$0] } ?? []) + buttons
    }

    /// Brings the lines being written into view, along with the buttons that finish
    /// them, or only the line the caret is on when there isn't room for them all.
    private func showCaret() {
        guard let editor, window?.firstResponder === editor.textView else { return }
        layoutSubtreeIfNeeded()
        bringIntoView?(editor.frame.union(footFrame), convert(editor.caretLine, from: editor.textView))
    }

    private func finishDraft(keeps: Bool) {
        send?(keeps ? .keepDraft(conflict) : .cancelDraft(conflict))
        giveBackKeyboard?()
    }

    @objc private func buttonPressed(_ button: ConflictCardButton) {
        // What a click changes can put another button under the pointer, and that's
        // not what a double-click meant to press.
        guard NSApp?.currentEvent?.isRepeatedClick != true else { return }
        switch button.kind {
        case .swap: send?(.swap(conflict))
        case .writeOwn, .edit: send?(.edit(conflict))
        case .ask: send?(.askAgent(conflict))
        case .stop: send?(.stopAgent(conflict))
        case .cancel: finishDraft(keeps: false)
        case .keepDraft: finishDraft(keeps: true)
        }
    }

    // MARK: Where things go

    /// The card itself, inside its margins.
    var cardFrame: NSRect {
        let top = ConflictCardLayout.topMargin
        return NSRect(
            x: ConflictCardLayout.sideMargin, y: top,
            width: max(0, bounds.width - 2 * ConflictCardLayout.sideMargin), height: layoutOfCard.bottom(lineHeight: metrics.lineHeight) - top
        )
    }

    private var footFrame: NSRect {
        let top = layoutOfCard.footTop(lineHeight: metrics.lineHeight) + 1
        return NSRect(x: cardFrame.minX, y: top, width: cardFrame.width, height: max(0, cardFrame.maxY - 1 - top))
    }

    override func layout() {
        super.layout()
        let foot = footFrame
        var right = foot.maxX - max(Self.footPadding, covered - ConflictCardLayout.sideMargin + 2)
        // In a narrow card the ones with an icon are only that, for what the foot says
        // to fit beside them.
        let words = min(footText.size().width, Self.roomForFootWords)
        func isTooWide(besides words: CGFloat) -> Bool { buttons.reduce(footTextStart + words) { $0 + $1.size.width + 4 } > right }
        buttons.forEach { $0.isOnlyIcon = false }
        if isTooWide(besides: words + 6) { buttons.forEach { $0.isOnlyIcon = $0.kind == .ask || $0.kind == .swap } }
        if isTooWide(besides: 0) { buttons.forEach { $0.isOnlyIcon = true } }
        for button in buttons.reversed() where button.kind != .swap {
            let size = button.size
            right -= size.width
            button.frame = NSRect(x: right, y: (foot.midY - size.height / 2).rounded(.down), width: size.width, height: size.height)
            right -= 4
        }
        if let swap = buttons.first(where: { $0.kind == .swap }) {
            let size = swap.size
            let x = min(footTextStart + footText.size().width.rounded(.up) + 6, right - size.width)
            swap.frame = NSRect(x: x, y: (foot.midY - size.height / 2).rounded(.down), width: size.width, height: size.height)
        }
        outline?.frame = cardFrame
        agentMark?.frame = NSRect(x: cardFrame.minX + Self.padding, y: (foot.midY - 8).rounded(), width: 16, height: 16)
        if let editor, let draft = layoutOfCard.draftFrame(lineHeight: metrics.lineHeight) {
            editor.textStart = textStart + DiffStyle.textPadding - cardFrame.minX - 1
            let height = editor.frame.height
            editor.frame = NSRect(x: cardFrame.minX + 1, y: draft.top + 1, width: max(0, cardFrame.width - 2), height: max(0, draft.bottom - draft.top - 1))
            // Room for another line, which the caret is on, has just been made.
            if height > 0, height != editor.frame.height { Task { [weak self] in self?.showCaret() } }
        }
        // What the foot says is cut off when it doesn't fit, so its tooltip says it.
        removeAllToolTips()
        if layoutOfCard.hasFoot, footText.size().width > footTextEnd - footTextStart {
            addToolTip(NSRect(x: footTextStart, y: foot.minY, width: footTextEnd - footTextStart, height: foot.height), owner: footText.string as NSString, userData: nil)
        }
        for (index, version) in layoutOfCard.versions.enumerated() where version.id == .suggestion {
            let area = headerFrame(of: index)
            if headerText(of: version).size().width > headerTextEnd - headerTextStart {
                addToolTip(area, owner: version.detail as NSString, userData: nil)
            }
        }
        needsDisplay = true
    }

    private func headerFrame(of index: Int) -> NSRect {
        let frame = layoutOfCard.frame(of: index, lineHeight: metrics.lineHeight)
        return NSRect(x: cardFrame.minX, y: frame.top + 1, width: cardFrame.width, height: frame.nameBottom - frame.top - 1)
    }

    private var headerTextStart: CGFloat {
        cardFrame.minX + Self.padding + (canResolve ? Self.checkSize + Self.gap : 0)
    }
    private var headerTextEnd: CGFloat { cardFrame.maxX - max(Self.padding, covered) }

    private var footTextStart: CGFloat {
        cardFrame.minX + Self.padding + (agentMark != nil ? 16 + 6 : note?.icon != nil ? 12 + 6 : 0)
    }
    private var footTextEnd: CGFloat {
        (buttons.map(\.frame.minX).min() ?? cardFrame.maxX - Self.padding) - 6
    }
    /// How much of what the foot says the buttons make room for. An agent can say more
    /// than fits in any card.
    private static let roomForFootWords: CGFloat = 200

    /// The version at a place in the card, from the line above its name to the one
    /// under its lines.
    private func version(at point: NSPoint) -> ConflictVersionID? {
        guard canResolve, card.draft == nil, cardFrame.contains(point) else { return nil }
        let index = layoutOfCard.versions.indices.first { index in
            let frame = layoutOfCard.frame(of: index, lineHeight: metrics.lineHeight)
            return point.y >= frame.top && point.y < frame.bottom
        }
        return index.map { layoutOfCard.versions[$0].id }
    }

    /// How far a version's name is from the top of the card's rows, for keeping it
    /// under the pointer when a version above it folds.
    static func top(of version: ConflictVersionID, in layout: ConflictCardLayout, lineHeight: CGFloat) -> CGFloat? {
        layout.versions.firstIndex { $0.id == version }.map { CGFloat(layout.versions[$0].header.lowerBound) * lineHeight }
    }

    // MARK: The pointer

    /// Everything but the versions' lines, which are the text's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        let inside = convert(point, from: superview)
        for view in subviews.reversed() where view !== outline && view !== agentMark {
            if let hit = view.hitTest(inside) { return hit }
        }
        guard bounds.contains(inside), cardFrame.contains(inside) else { return nil }
        return isOverLines(inside) ? nil : self
    }

    /// Whether a place is on a version's lines, where the text takes the pointer.
    private func isOverLines(_ point: NSPoint) -> Bool {
        guard point.x >= textStart else { return false }
        let row = Int((point.y / metrics.lineHeight).rounded(.down))
        return layoutOfCard.versions.contains { $0.body.contains(row) }
    }

    /// Follows the pointer, which is at a place in this view or somewhere else.
    func pointerMoved(to point: NSPoint?) {
        hovered = point.flatMap(version(at:))
        for button in buttons { button.isHovering = point.map(button.frame.contains) ?? false }
    }

    override func mouseDown(with event: NSEvent) {
        send?(.makeCurrent(conflict))
        pressed = event.clickCount > 1 ? nil : version(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed, version(at: convert(event.locationInWindow, from: nil)) == pressed else { return }
        toggle(pressed)
    }

    /// A click on a version's lines, which didn't select any.
    func clicked(at point: NSPoint) {
        if let version = version(at: point) { toggle(version) } else { send?(.makeCurrent(conflict)) }
    }

    private func toggle(_ version: ConflictVersionID) {
        guard canResolve else { return }
        send?(.toggle(conflict, version))
    }

    override func scrollWheel(with event: NSEvent) {
        if let scrollTarget { scrollTarget.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
        if let editor { addCursorRect(editor.frame, cursor: .iBeam) }
    }

    // MARK: Drawing

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = cardFrame
        let lineHeight = metrics.lineHeight
        func fill(_ rect: NSRect, _ color: NSColor?) {
            ConflictColors.panel.setFill()
            rect.fill()
            guard let color else { return }
            color.setFill()
            rect.fill(using: .sourceOver)
        }

        for (index, version) in layoutOfCard.versions.enumerated() {
            let area = layoutOfCard.frame(of: index, lineHeight: lineHeight)
            let color = version.isKept ? nil : version.isFolded ? ConflictColors.folded : ConflictCardLayout.tint(version.id)
            fill(NSRect(x: frame.minX, y: area.top, width: frame.width, height: area.nameBottom - area.top), color)
            // The padding under its lines, which is on the next part's rows.
            let end = CGFloat(version.body.upperBound) * lineHeight
            if area.bottom > end { fill(NSRect(x: frame.minX, y: end, width: frame.width, height: area.bottom - end), color) }
        }
        if let draft = layoutOfCard.draftFrame(lineHeight: lineHeight) {
            fill(NSRect(x: frame.minX, y: draft.top, width: frame.width, height: draft.bottom - draft.top), nil)
        }
        let footTop = layoutOfCard.footTop(lineHeight: lineHeight)
        fill(NSRect(x: frame.minX, y: footTop, width: frame.width, height: max(0, bounds.height - footTop)), nil)

        // The lines between the parts.
        NSColor.separatorColor.setFill()
        let tops = layoutOfCard.versions.indices.dropFirst().map { layoutOfCard.frame(of: $0, lineHeight: lineHeight).top }
            + (layoutOfCard.draftFrame(lineHeight: lineHeight).map { [$0.top] } ?? []) + (layoutOfCard.hasFoot ? [footTop] : [])
        for top in tops { NSRect(x: frame.minX, y: top, width: frame.width, height: 1).fill(using: .sourceOver) }

        // The panel around the card, over the text that goes behind it.
        let edge = NSBezierPath(rect: bounds)
        edge.append(NSBezierPath(roundedRect: frame, xRadius: ConflictCardLayout.cornerRadius, yRadius: ConflictCardLayout.cornerRadius))
        edge.windingRule = .evenOdd
        ConflictColors.panel.setFill()
        edge.fill()

        let isCurrent = status.current == conflict && canResolve && !isWorking
        if isCurrent {
            let ring = NSBezierPath(
                roundedRect: frame.insetBy(dx: -1.5, dy: -1.5), xRadius: ConflictCardLayout.cornerRadius + 1.5, yRadius: ConflictCardLayout.cornerRadius + 1.5
            )
            ring.lineWidth = 3
            ConflictColors.currentGlow.setStroke()
            ring.stroke()
        }
        let border = NSBezierPath(
            roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: ConflictCardLayout.cornerRadius - 0.5, yRadius: ConflictCardLayout.cornerRadius - 0.5
        )
        (isCurrent || isWorking ? ConflictColors.current : ConflictColors.edge).setStroke()
        border.stroke()

        for (index, version) in layoutOfCard.versions.enumerated() { drawHeader(version, in: headerFrame(of: index)) }
        if layoutOfCard.hasFoot { drawFoot() }
    }

    private func drawHeader(_ version: ConflictCardLayout.Version, in area: NSRect) {
        if canResolve {
            drawCheck(
                in: NSRect(x: area.minX + Self.padding, y: (area.midY - Self.checkSize / 2).rounded(), width: Self.checkSize, height: Self.checkSize),
                isOn: version.isKept, isHovering: hovered == version.id
            )
        }
        draw(headerText(of: version), from: headerTextStart, to: headerTextEnd, in: area)
    }

    /// The check that a file has when it's staged, since it says the same: this is
    /// in.
    private func drawCheck(in box: NSRect, isOn: Bool, isHovering: Bool) {
        let shape = NSBezierPath(roundedRect: box.insetBy(dx: 0.625, dy: 0.625), xRadius: 4, yRadius: 4)
        ConflictColors.panel.setFill()
        shape.fill()
        if isHovering {
            ConflictColors.actionHover.setFill()
            shape.fill()
        }
        (isOn || isHovering ? ConflictColors.action : ConflictColors.checkOutline).setStroke()
        shape.lineWidth = 1.25
        shape.stroke()
        if isOn { Self.draw(.check, size: 9, weight: .black, color: ConflictColors.action, centeredIn: box) }
    }

    private static func draw(_ icon: Icon, size: CGFloat, weight: NSFont.Weight, color: NSColor, centeredIn box: NSRect) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight).applying(.init(paletteColors: [color]))
        guard let image = icon.nsImage?.withSymbolConfiguration(configuration) else { return }
        draw(image, centeredIn: box)
    }

    private static func draw(_ image: NSImage, centeredIn box: NSRect) {
        let size = image.size
        image.draw(
            in: NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
    }

    private func headerText(of version: ConflictCardLayout.Version) -> NSAttributedString {
        let color: NSColor = switch version.id {
        case _ where version.isKept: .labelColor
        case .ours: ConflictColors.ours
        case .theirs: ConflictColors.theirs
        case .suggestion, .own: ConflictColors.action
        }
        let text = NSMutableAttributedString(string: version.name, attributes: [
            .font: NSFont.systemFont(ofSize: Self.fontSize + 0.5, weight: version.isFolded ? .medium : .semibold),
            .foregroundColor: color,
            .paragraphStyle: Self.oneLine,
        ])
        guard !version.detail.isEmpty else { return text }
        // Two spaces set the name apart from what follows it.
        text.append(NSAttributedString(string: "  " + version.detail, attributes: [
            .font: NSFont.systemFont(ofSize: Self.fontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: Self.oneLine,
        ]))
        return text
    }

    /// What the foot says: what's kept, or what to do.
    var footWords: String {
        if card.draft != nil { return "Your own lines" }
        if let words = status.working[conflict] { return words }
        if let kept = card.keptTitle(sides) { return kept }
        if let note { return note.words }
        return card.isWholeFile ? "Keep one" : "Keep one, or both"
    }

    private var footText: NSAttributedString {
        NSAttributedString(string: footWords, attributes: [
            .font: NSFont.systemFont(ofSize: Self.fontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: Self.oneLine,
        ])
    }

    private func drawFoot() {
        let area = footFrame
        if agentMark == nil, let icon = note?.icon {
            Self.draw(icon, size: 11, weight: .regular, color: .secondaryLabelColor, centeredIn: NSRect(x: area.minX + Self.padding, y: area.midY - 6, width: 12, height: 12))
        }
        // Less than a word of it says nothing.
        if footTextEnd - footTextStart >= 32 { draw(footText, from: footTextStart, to: footTextEnd, in: area) }
    }

    private func draw(_ text: NSAttributedString, from start: CGFloat, to end: CGFloat, in area: NSRect) {
        let height = text.size().height.rounded(.up)
        text.draw(
            with: NSRect(x: start, y: (area.midY - height / 2).rounded(), width: max(0, end - start), height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }

    private static let oneLine: NSParagraphStyle = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return paragraph
    }()

    /// The buttons' titles, for tests.
    var buttonTitles: [String] { buttons.map(\.title) }

    func button(titled title: String) -> NSButton? { buttons.first { $0.title == title } }
}

/// A version of a conflict, for VoiceOver: a check that says what it keeps.
nonisolated private final class ConflictVersionElement: NSAccessibilityElement, @unchecked Sendable {
    // Only the main thread asks for it, as with everything in a view.
    var press: (@MainActor @Sendable () -> Void)?

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        MainActor.assumeIsolated { press() }
        return true
    }
}

/// A button at the foot of a conflict's card.
final class ConflictCardButton: NSButton {
    enum Kind: Hashable {
        case swap, writeOwn, edit, ask, stop, cancel, keepDraft
    }

    let kind: Kind
    var isHovering = false {
        didSet { if isHovering != oldValue { updateLook() } }
    }
    private var isPressing = false {
        didSet { updateLook() }
    }
    private var agent: ConflictStatus.Agent?
    /// Whether it leaves out its words, if it has an icon to show instead.
    var isOnlyIcon = false {
        didSet { if isOnlyIcon != oldValue { needsDisplay = true } }
    }

    private static let padding: CGFloat = 9
    private static let height: CGFloat = 24
    private static let iconGap: CGFloat = 5

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        setButtonType(.momentaryChange)
        updateLook()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Buttons aren't loaded from files")
    }

    func show(_ agent: ConflictStatus.Agent?) {
        guard agent != self.agent || title.isEmpty else { return }
        self.agent = agent
        updateLook()
    }

    private var words: String {
        switch kind {
        case .swap: "Swap"
        case .writeOwn: "Write Your Own"
        case .edit: "Edit"
        case .ask: agent?.title ?? ""
        case .stop: "Stop"
        case .cancel: "Cancel"
        case .keepDraft: "Keep These"
        }
    }

    private var help: String {
        switch kind {
        case .swap: "Turn the order around"
        case .writeOwn: "Write the lines to keep (E)"
        case .edit: "Change your lines (E)"
        case .ask: agent?.help ?? ""
        case .stop: "Stop the agent"
        case .cancel: "Close without keeping these lines (Esc)"
        case .keepDraft: "Keep these lines (⌘↩)"
        }
    }

    private var icon: NSImage? {
        switch kind {
        case .ask: agent?.icon?.nsImage?.withSymbolConfiguration(.init(pointSize: 11.5, weight: .regular))
        case .swap: Icon.sort.nsImage?.withSymbolConfiguration(.init(pointSize: 10.5, weight: .medium))
        case .writeOwn where isOnlyIcon, .edit where isOnlyIcon: Icon.pencil.nsImage?.withSymbolConfiguration(.init(pointSize: 11.5, weight: .regular))
        default: nil
        }
    }

    /// The ones that only matter once something else is decided are plain gray
    /// words, and the one that finishes what's being written is filled.
    private var isPlain: Bool { kind != .cancel && kind != .keepDraft }

    private var titleColor: NSColor {
        kind == .keepDraft ? .white : isPlain && !isHovering ? .secondaryLabelColor : .labelColor
    }

    private var text: NSAttributedString {
        NSAttributedString(string: words, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: isPlain ? .regular : .medium), .foregroundColor: titleColor,
        ])
    }

    var size: NSSize {
        if isOnlyIcon, let icon { return NSSize(width: (icon.size.width + Self.padding * 2).rounded(.up), height: Self.height) }
        let iconWidth = icon.map { $0.size.width + Self.iconGap } ?? 0
        return NSSize(width: (text.size().width + iconWidth + Self.padding * 2).rounded(.up), height: Self.height)
    }

    override func mouseDown(with event: NSEvent) {
        isPressing = true
        // This returns when the button is let go.
        super.mouseDown(with: event)
        isPressing = false
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateLook()
    }

    private func updateLook() {
        title = words
        toolTip = help
        setAccessibilityLabel(words)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
        if kind == .keepDraft {
            ConflictColors.actionFill.setFill()
            shape.fill()
            NSColor(white: 1, alpha: isPressing ? 0.22 : isHovering ? 0.12 : 0).setFill()
            shape.fill()
        } else {
            HunkButton.fill(isHovering: isHovering, isPressing: isPressing).setFill()
            shape.fill()
            if kind == .cancel || kind == .ask && isHovering {
                (kind == .ask ? ConflictColors.action : ConflictColors.edge).setStroke()
                shape.stroke()
            }
        }
        var x = Self.padding
        if let icon {
            let size = icon.size
            let tinted = NSImage(size: size, flipped: false) { [titleColor] rect in
                icon.draw(in: rect)
                guard icon.isTemplate else { return true }
                titleColor.setFill()
                rect.fill(using: .sourceIn)
                return true
            }
            tinted.draw(
                in: NSRect(x: x, y: (bounds.midY - size.height / 2), width: size.width, height: size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
            x += size.width + Self.iconGap
            if isOnlyIcon { return }
        }
        let text = text
        let size = text.size()
        text.draw(at: NSPoint(x: x, y: (bounds.midY - size.height / 2).rounded()))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }
}

/// Where someone writes the lines a conflict keeps, in its card and in the code's
/// own font and place. ⌘↩ keeps them and Esc closes it.
final class ConflictDraftView: NSScrollView {
    let draft: ConflictDraft
    let textView: ConflictDraftTextView
    /// Says that there are more or fewer lines than before.
    var changedLines: (() -> Void)?
    var movedCaret: (() -> Void)?
    var finished: ((_ keeps: Bool) -> Void)? {
        get { textView.finished }
        set { textView.finished = newValue }
    }

    var metrics: DiffMetrics {
        didSet { if metrics !== oldValue { followMetrics() } }
    }

    /// Where the lines start, which is under the other versions' lines.
    var textStart: CGFloat = 0 {
        didSet {
            guard textStart != oldValue else { return }
            textView.textContainerInset = NSSize(width: max(0, textStart), height: ConflictCardLayout.draftPadding)
        }
    }

    init(_ draft: ConflictDraft, metrics: DiffMetrics) {
        self.draft = draft
        self.metrics = metrics
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 1e7, height: 1e7))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        textView = ConflictDraftTextView(frame: .zero, textContainer: container)
        self.storage = storage
        super.init(frame: .zero)
        drawsBackground = false
        contentView.drawsBackground = false
        hasHorizontalScroller = true
        hasVerticalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        verticalScrollElasticity = .none

        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.insertionPointColor = ConflictColors.action
        textView.setAccessibilityLabel("Your own lines")
        textView.string = draft.text
        textView.delegate = self
        documentView = textView
        followMetrics()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    /// The text view doesn't keep the text it was given.
    private let storage: NSTextStorage

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Drafts aren't loaded from files")
    }

    private func followMetrics() {
        textView.font = metrics.font
        textView.defaultParagraphStyle = metrics.paragraph
        let attributes: [NSAttributedString.Key: Any] = [
            .font: metrics.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: metrics.paragraph,
        ]
        textView.typingAttributes = attributes
        storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        textView.minSize = contentSize
        if textView.frame.width < contentSize.width || textView.frame.height < contentSize.height {
            textView.setFrameSize(NSSize(width: max(textView.frame.width, contentSize.width), height: max(textView.frame.height, contentSize.height)))
        }
    }

    /// The line the caret is on, in the text view.
    var caretLine: NSRect {
        let before = (textView.string as NSString).substring(to: textView.selectedRange().location)
        let line = CGFloat(before.utf8.count { $0 == UInt8(ascii: "\n") })
        return NSRect(x: 0, y: textView.textContainerOrigin.y + line * metrics.lineHeight, width: 1, height: metrics.lineHeight)
    }

    /// Only sideways, since it's as tall as its lines. The rest of the file scrolls
    /// under the pointer as it does everywhere else.
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }
}

extension ConflictDraftView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        let lines = draft.lineCount
        draft.text = textView.string
        if draft.lineCount != lines { changedLines?() }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        movedCaret?()
    }
}

final class ConflictDraftTextView: NSTextView {
    var finished: ((_ keeps: Bool) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if window?.firstResponder === self, modifiers == .command, event.keyCode == 36 || event.keyCode == 76 {
            finished?(true)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        finished?(false)
    }
}
