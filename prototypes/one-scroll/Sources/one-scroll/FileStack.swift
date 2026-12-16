import AppKit
import DiffUI
import GitCore

/// Every changed file in one scroll. Rows are all one height and lines don't
/// wrap, so each file's height is known from its patch alone, and so is where
/// everything goes, before any text is built.
///
/// Only the files in view have views. A file's diff is the one Roga has today,
/// with its own scroll view, and it's only as tall as the part of it in view.
/// As the stack scrolls, this moves that view along and scrolls the text inside
/// it by as much, so a file of 40,000 lines costs what it does on its own.
final class FileStack: NSObject {
    struct Entry {
        var file: ChangedFile
        var isOpen: Bool
        var isStaged = false
        /// Where the text is scrolled to sideways.
        var sideways: CGFloat = 0
    }

    /// A diff view that's showing a file, or a spare one.
    private final class Body {
        let controller = DiffTextController()
        var index: Int?
        var document: DiffDocument?

        init() {
            controller.scrollView.hasVerticalScroller = false
            controller.scrollView.verticalScrollElasticity = .none
            controller.scrollView.scrollerStyle = .overlay
            // So that the buttons on a hunk's band show.
            controller.stageHunk = { _ in NSSound.beep() }
            controller.discardHunk = { _ in NSSound.beep() }
        }
    }

    let scrollView = StackScrollView()
    private let stack = StackView()
    private(set) var entries: [Entry] = []
    /// Where each file starts, and then where the last one ends.
    private var tops: [CGFloat] = [0]

    private var bodies: [Int: Body] = [:]
    private var spareBodies: [Body] = []
    private var headers: [Int: FileHeader] = [:]
    private var spareHeaders: [FileHeader] = []

    /// Documents for the files near the view, and the tasks building them.
    private var documents: [Int: DiffDocument] = [:]
    private var builds: [Int: Task<Void, Never>] = [:]

    /// Files with more changed lines than this start out folded. 0 folds none.
    var foldOver = 500
    /// A file in view that hasn't been built yet is built right there if it has no
    /// more rows than this, rather than showing empty for a moment.
    var buildAtOnce = 200
    /// How many of the view's heights to build ahead of it, each way.
    var reach: CGFloat = 2

    private(set) var bodiesMade = 0

    override init() {
        super.init()
        scrollView.documentView = stack
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.verticalLineScroll = 17
        let clip = scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        clip.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
        NotificationCenter.default.addObserver(self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: clip)
    }

    // MARK: What it shows

    var height: CGFloat { tops[entries.count] }

    func append(_ files: [ChangedFile]) {
        let first = entries.count
        for file in files {
            let isLong = foldOver > 0 && file.added + file.removed > foldOver
            entries.append(Entry(file: file, isOpen: !isLong))
        }
        measure(from: first)
        place()
    }

    private func bodyHeight(_ entry: Entry) -> CGFloat {
        entry.isOpen && entry.file.rows > 0 ? DiffTextController.height(lines: entry.file.rows) : 0
    }

    private func measure(from first: Int) {
        tops.removeSubrange((first + 1)...)
        tops.reserveCapacity(entries.count + 1)
        var top = tops[first]
        for entry in entries[first...] {
            top += FileHeader.height + bodyHeight(entry)
            tops.append(top)
        }
        stack.setFrameSize(NSSize(width: scrollView.contentSize.width, height: max(top, scrollView.contentSize.height)))
    }

    /// Folds or opens a file, and keeps its row where it is on screen, even when
    /// it's held at the top with the start of its file far above.
    func setOpen(_ isOpen: Bool, at index: Int) {
        guard entries[index].isOpen != isOpen else { return }
        entries[index].isOpen = isOpen
        let isHeld = tops[index] < scrollView.contentView.bounds.minY
        measure(from: index)
        if isHeld { scroll(to: tops[index]) }
        place()
    }

    func setStaged(_ isStaged: Bool, at index: Int) {
        entries[index].isStaged = isStaged
        setOpen(!isStaged, at: index)
        place()
    }

    /// Folds or opens every file, and stays at the file at the top of the view.
    func setAllOpen(_ isOpen: Bool) {
        let index = index(at: scrollView.contentView.bounds.minY)
        for index in entries.indices { entries[index].isOpen = isOpen }
        measure(from: 0)
        if let index { scroll(to: tops[index]) }
        place()
    }

    func top(of index: Int) -> CGFloat { tops[index] }

    func scroll(to y: CGFloat) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, stack.frame.height - clip.bounds.height))))
        scrollView.reflectScrolledClipView(clip)
    }

    /// How much of the view is a file whose text isn't there yet.
    var emptyHeight: CGFloat {
        bodies.values.reduce(0) { $1.document == nil && !$1.controller.view.isHidden ? $0 + $1.controller.view.frame.height : $0 }
    }

    /// How far sideways each file in view is.
    var sidewaysInView: [CGFloat] {
        bodies.sorted { $0.key < $1.key }.filter { !$0.value.controller.view.isHidden }.map { $0.value.controller.scrollView.contentView.bounds.minX }
    }

    // MARK: Where things go

    @objc private func scrolled() { place() }

    @objc private func resized() {
        stack.setFrameSize(NSSize(width: scrollView.contentSize.width, height: max(height, scrollView.contentSize.height)))
        place()
    }

    /// The file at a height in the stack.
    private func index(at y: CGFloat) -> Int? {
        guard !entries.isEmpty, y < height else { return entries.isEmpty ? nil : entries.count - 1 }
        var low = 0, high = entries.count
        while high - low > 1 {
            let middle = (low + high) / 2
            if tops[middle] <= y { low = middle } else { high = middle }
        }
        return low
    }

    private func place() {
        let visible = scrollView.contentView.bounds
        guard visible.height > 0, let first = index(at: max(0, visible.minY)), let last = index(at: max(0, visible.maxY - 1)) else { return }
        let range = first...last

        for (index, header) in headers where !range.contains(index) {
            headers[index] = nil
            header.isHidden = true
            spareHeaders.append(header)
        }
        for (index, body) in bodies where !range.contains(index) || !entries[index].isOpen {
            bodies[index] = nil
            entries[index].sideways = body.controller.scrollView.contentView.bounds.minX
            body.index = nil
            body.document = nil
            body.controller.view.isHidden = true
            spareBodies.append(body)
        }
        for index in range {
            placeHeader(index, in: visible)
            placeBody(index, in: visible)
        }
        buildAround(visible)
    }

    private func placeHeader(_ index: Int, in visible: NSRect) {
        let header: FileHeader
        if let shown = headers[index] {
            header = shown
        } else {
            header = spareHeaders.popLast() ?? FileHeader()
            if header.superview == nil { stack.addSubview(header) }
            header.isHidden = false
            header.toggle = { [weak self] in
                guard let self else { return }
                setOpen(!entries[index].isOpen, at: index)
            }
            header.stage = { [weak self] in
                guard let self else { return }
                setStaged(!entries[index].isStaged, at: index)
            }
            headers[index] = header
        }
        let entry = entries[index], file = entry.file
        header.content = .init(path: file.path, letter: file.letter, added: file.added, removed: file.removed, isOpen: entry.isOpen, isStaged: entry.isStaged)
        // The row stays at the top of the view until its file has gone by.
        let y = min(max(tops[index], visible.minY), tops[index + 1] - FileHeader.height)
        header.frame = NSRect(x: 0, y: y, width: visible.width, height: FileHeader.height)
    }

    private func placeBody(_ index: Int, in visible: NSRect) {
        guard bodyHeight(entries[index]) > 0 else { return }
        let start = tops[index] + FileHeader.height
        let top = max(start, visible.minY + FileHeader.height)
        let bottom = min(tops[index + 1], visible.maxY)

        let body: Body
        if let shown = bodies[index] {
            body = shown
        } else {
            body = spareBodies.popLast() ?? makeBody()
            body.index = index
            bodies[index] = body
        }
        let view = body.controller.view
        guard bottom > top else {
            view.isHidden = true
            return
        }
        let frame = NSRect(x: 0, y: top, width: visible.width, height: bottom - top)
        if view.frame != frame { view.frame = frame }
        view.layoutSubtreeIfNeeded()

        if body.document == nil {
            if documents[index] == nil, entries[index].file.rows <= buildAtOnce {
                builds.removeValue(forKey: index)?.cancel()
                documents[index] = DiffTextBuilder.document(forShort: entries[index].file.patch)
            }
            if let document = documents[index] {
                body.controller.show(document)
                body.document = document
                view.layoutSubtreeIfNeeded()
                body.controller.scrollView.contentView.scroll(to: NSPoint(x: entries[index].sideways, y: 0))
            }
        }
        // It stays in view while it's empty, with nothing in it from another file.
        view.alphaValue = body.document == nil ? 0 : 1
        view.isHidden = false
        let clip = body.controller.scrollView.contentView
        let origin = NSPoint(x: clip.bounds.minX, y: top - start)
        if body.document != nil, clip.bounds.origin != origin {
            clip.scroll(to: origin)
            body.controller.scrollView.reflectScrolledClipView(clip)
        }
    }

    private func makeBody() -> Body {
        let body = Body()
        bodiesMade += 1
        // Under every file's row, which stays over the text going by.
        stack.addSubview(body.controller.view, positioned: .below, relativeTo: nil)
        return body
    }

    /// Builds the text of the files in view and near it, away from the main
    /// actor, and lets go of the rest.
    private func buildAround(_ visible: NSRect) {
        let near = visible.insetBy(dx: 0, dy: -visible.height * reach)
        guard let first = index(at: max(0, near.minY)), let last = index(at: max(0, near.maxY)) else { return }
        let range = first...last
        for index in documents.keys where !range.contains(index) { documents[index] = nil }
        for (index, build) in builds where !range.contains(index) {
            build.cancel()
            builds[index] = nil
        }
        for index in range where entries[index].isOpen && documents[index] == nil && builds[index] == nil && entries[index].file.rows > 0 {
            let patch = entries[index].file.patch
            builds[index] = Task { [weak self] in
                let document = await DiffTextBuilder.document(for: patch)
                guard !Task.isCancelled, let self else { return }
                builds[index] = nil
                documents[index] = document
                if bodies[index] != nil { placeBody(index, in: scrollView.contentView.bounds) }
            }
        }
    }
}

/// The stack moves its files' views as it scrolls, so they have to be drawn in the
/// same turn. With responsive scrolling, AppKit could show the text's new place
/// before the views had caught up.
final class StackScrollView: NSScrollView {
    override class var isCompatibleWithResponsiveScrolling: Bool { false }
}

private final class StackView: NSView {
    override var isFlipped: Bool { true }
    override class var isCompatibleWithResponsiveScrolling: Bool { false }
}
