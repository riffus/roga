import AppKit
import GitCore
import IconUI
import Testing
@testable import DiffUI

@Suite(.timeLimit(.minutes(1)))
struct DiffTextControllerTests {
    func document(_ text: String = "@@ -1 +1 @@\n-old\n+new\n") throws -> DiffDocument {
        DiffTextBuilder.build(try PatchParser.parse(Array(text.utf8)))
    }

    func text(of controller: DiffTextController) -> NSTextView {
        controller.scrollView.documentView as! NSTextView
    }

    func longDocument() throws -> DiffDocument {
        try document("@@ -0,0 +1,500 @@\n" + (1...500).map { "+line \($0)\n" }.joined())
    }

    @Test func bringsTheCurrentMatchIntoView() throws {
        let document = try longDocument()
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(document)

        let matches = document.ranges(of: "line 450")
        controller.showMatches(matches, current: 0)
        #expect(controller.scrollView.contentView.bounds.minY == 0)
        controller.scrollToCurrentMatch()

        let rows = controller.scrollView.contentView.bounds.minY / DiffMetrics.current.lineHeight
        #expect((430...451).contains(Int(rows)))
    }

    /// A sample of a diff, as in Settings, is only for looking at.
    @Test func aPictureCantBeSelectedOrScrolled() throws {
        let controller = DiffTextController()
        #expect(text(of: controller).isSelectable)
        #expect(controller.scrollView.hasVerticalScroller)

        controller.isPicture = true
        // Showing a document sets the text view up again.
        controller.show(try document())
        #expect(!text(of: controller).isSelectable)
        #expect(!controller.scrollView.hasVerticalScroller)
        #expect(!controller.scrollView.hasHorizontalScroller)
        // It's given the height that shows all of its lines: three rows here.
        #expect(DiffTextController.height(lines: 3) == 3 * DiffMetrics.current.lineHeight + 8)
    }

    @Test func selectsTheCurrentMatchWhenTheSearchEnds() throws {
        let document = try longDocument()
        let controller = DiffTextController()
        controller.show(document)
        let matches = document.ranges(of: "line 3")
        controller.showMatches(matches, current: 1)
        controller.endFind()
        #expect(text(of: controller).selectedRange() == matches[1])

        // A search that found nothing leaves the selection alone.
        controller.showMatches([], current: nil)
        controller.endFind()
        #expect(text(of: controller).selectedRange() == matches[1])
    }

    @Test func handsADocumentToANewController() throws {
        // What happens when a window goes to another worktree and back.
        let document = try document()
        var first: DiffTextController? = DiffTextController()
        first?.show(document)
        let second = DiffTextController()
        second.show(document)
        #expect(text(of: second).string == "\n\nold\nnew\n")

        // A text view going away can take the text with it.
        autoreleasepool { first = nil }
        #expect(first == nil)
        #expect(text(of: second).string == "\n\nold\nnew\n")
        #expect(document.container.textView === text(of: second))
    }

    @Test func keepsADocumentAfterTheControllerShowingItGoesAway() throws {
        let document = try document()
        autoreleasepool {
            let first = DiffTextController()
            first.show(document)
        }
        let second = DiffTextController()
        second.show(document)
        #expect(text(of: second).string == "\n\nold\nnew\n")
    }

    private func conflicted(_ text: String = "top\n<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> origin/main\nend\n")
        -> (controller: DiffTextController, file: ConflictedFile, sides: ConflictSides) {
        let sides = ConflictSides(
            ours: .init(name: "main", detail: "a", keepTitle: "Keep main's", keptTitle: "Kept main's"),
            theirs: .init(name: "origin/main", detail: "b", keepTitle: "Keep theirs", keptTitle: "Kept theirs")
        )
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 300)
        controller.view.layoutSubtreeIfNeeded()
        return (controller, ConflictedFile.parse(Array(text.utf8)), sides)
    }

    private func window(_ controller: DiffTextController) -> NSWindow {
        let window = NSWindow(contentRect: controller.view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.view
        return window
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint, in card: NSView) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: card.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: card.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0
        ))
    }

    /// A card is over its conflict's rows and as wide as the view, line numbers and
    /// all, so that it stays put as the text scrolls sideways (decision 203).
    @Test func aConflictsCardIsOverItsRows() throws {
        let (controller, file, sides) = conflicted()
        controller.resolveConflict = { _ in }
        let document = DiffTextBuilder.build(file, sides: sides)
        controller.show(document)
        let card = try #require(controller.conflictCards[0])
        let textView = text(of: controller)
        let lineHeight = DiffMetrics.current.lineHeight
        #expect(controller.view.convert(card.frame, to: textView).minY == textView.textContainerOrigin.y + lineHeight)
        #expect(card.frame.height == CGFloat(try #require(document.conflicts?.cards[0].rows.count)) * lineHeight)
        #expect(card.frame.minX == 0 && card.frame.width == 600)
        #expect(card.cardFrame.minX < controller.scrollView.frame.minX)
        #expect(card.footWords == "Keep one, or both")
        #expect(card.buttonTitles == ["Write Your Own"])

        controller.conflictStatus.agent = .init(title: "Ask Claude", icon: nil, help: "")
        #expect(card.buttonTitles == ["Write Your Own", "Ask Claude"])
        // A file without conflicts has no cards.
        controller.show(try self.document())
        #expect(controller.conflictCards.isEmpty)
    }

    /// All of a version is its check's button. Its lines are text, which takes the
    /// pointer itself so that they can be selected.
    @Test func aWholeVersionIsAButton() throws {
        let (controller, file, sides) = conflicted()
        var requests: [ConflictRequest] = []
        controller.resolveConflict = { requests.append($0) }
        controller.show(DiffTextBuilder.build(file, sides: sides))
        let window = window(controller)
        defer { window.close() }
        controller.updateConflictCards()
        let card = try #require(controller.conflictCards[0])
        let layout = card.layoutOfCard
        let lineHeight = DiffMetrics.current.lineHeight
        let name = NSPoint(x: 200, y: layout.frame(of: 1, lineHeight: lineHeight).nameBottom - 8)
        let line = NSPoint(x: 200, y: (CGFloat(layout.versions[1].body.lowerBound) + 0.5) * lineHeight)
        func hit(_ point: NSPoint) -> NSView? { card.hitTest(card.convert(point, to: card.superview)) }
        #expect(hit(name) === card)
        #expect(hit(line) == nil)
        // The line numbers' part of it isn't text.
        #expect(hit(NSPoint(x: 12, y: line.y)) === card)
        #expect(hit(NSPoint(x: 2, y: line.y)) == nil)

        card.mouseDown(with: try event(.leftMouseDown, at: name, in: card))
        card.mouseUp(with: try event(.leftMouseUp, at: name, in: card))
        #expect(requests == [.makeCurrent(0), .toggle(0, .theirs)])
        // Letting go somewhere else takes it back.
        requests = []
        card.mouseDown(with: try event(.leftMouseDown, at: name, in: card))
        card.mouseUp(with: try event(.leftMouseUp, at: NSPoint(x: 200, y: 12), in: card))
        #expect(requests == [.makeCurrent(0)])
        // The text says when it was clicked without anything being selected.
        requests = []
        (text(of: controller) as? DiffTextView)?.clicked?(card.convert(line, to: nil))
        #expect(requests == [.toggle(0, .theirs)])

        // VoiceOver has a check for each.
        let checks = try #require(card.accessibilityChildren()).compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .checkBox }
        #expect(checks.map { $0.accessibilityLabel() } == ["Keep main's", "Keep theirs"])
        requests = []
        #expect(checks[0].accessibilityPerformPress())
        #expect(requests == [.toggle(0, .ours)])
    }

    @Test func theFootSaysWhatsKeptAndWhatTheAgentIsDoing() throws {
        let (controller, file, sides) = conflicted()
        controller.resolveConflict = { _ in }
        controller.conflictStatus.agent = .init(title: "Ask Claude", icon: nil, help: "")
        func card(_ card: ConflictCard) throws -> ConflictCardView {
            controller.show(DiffTextBuilder.build(file, cards: [0: card], sides: sides))
            return try #require(controller.conflictCards[0])
        }
        #expect(try card(ConflictCard(kept: .ours)).footWords == "Kept main's")
        #expect(try card(ConflictCard(kept: .both)).footWords == "Kept both, main first")
        #expect(try card(ConflictCard(kept: .both)).buttonTitles == ["Swap", "Write Your Own", "Ask Claude"])

        var asked = ConflictCard()
        controller.conflictStatus.working = [0: "Claude Code is reading both sides…"]
        #expect(try card(asked).footWords == "Claude Code is reading both sides…")
        #expect(try card(asked).buttonTitles == ["Stop"])

        controller.conflictStatus.working = [:]
        controller.conflictStatus.notes = [0: .init(words: "Neither side says why.", icon: nil)]
        #expect(try card(asked).footWords == "Neither side says why.")
        // It gave its answer, so it isn't asked again.
        #expect(try card(asked).buttonTitles == ["Write Your Own"])

        controller.conflictStatus.notes = [:]
        asked.suggestion = .init(lines: [], name: "", reason: "", keepTitle: "", keptTitle: "Kept Claude Code's")
        #expect(try card(asked).buttonTitles == ["Write Your Own"])
        asked.kept = .suggestion
        #expect(try card(asked).footWords == "Kept Claude Code's")
        asked.own = Array("mine\n".utf8)
        asked.kept = .own
        #expect(try card(asked).footWords == "Kept your own")
        #expect(try card(asked).buttonTitles == ["Edit"])

        asked.isWholeFile = true
        asked.kept = nil
        #expect(try card(asked).footWords == "Keep one")
        #expect(try card(asked).buttonTitles.isEmpty)
    }

    /// The buttons stay in the card and off what it says, however narrow it is.
    @Test(arguments: [180.0, 230, 357, 700])
    func theFootFitsANarrowCard(width: CGFloat) throws {
        let (controller, file, sides) = conflicted()
        controller.resolveConflict = { _ in }
        controller.conflictStatus.agent = .init(title: "Ask Claude", icon: .claude, help: "")
        controller.view.setFrameSize(NSSize(width: width, height: 400))
        for kept in [nil, ConflictCard.Kept.both] {
            controller.show(DiffTextBuilder.build(file, cards: [0: ConflictCard(kept: kept)], sides: sides))
            let card = try #require(controller.conflictCards[0])
            card.layoutSubtreeIfNeeded()
            let frames = card.subviews.filter { $0 is ConflictCardButton }.map(\.frame).sorted { $0.minX < $1.minX }
            #expect(frames.count == (kept == nil ? 2 : 3))
            #expect(frames.allSatisfy { card.cardFrame.contains($0) }, "\(frames)")
            #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.maxX <= $1.minX }, "\(frames)")
        }
    }

    /// A card that can't be resolved here, such as one in an older jj change, only
    /// shows its versions.
    @Test func aCardThatCantBeResolvedHasNoChecks() throws {
        let (controller, file, sides) = conflicted()
        controller.show(DiffTextBuilder.build(file, sides: sides, canResolve: false))
        let card = try #require(controller.conflictCards[0])
        #expect(!card.layoutOfCard.hasFoot)
        #expect(card.buttonTitles.isEmpty)
        let window = window(controller)
        defer { window.close() }
        var requests = 0
        card.send = { if case .toggle = $0 { requests += 1 } }
        let name = NSPoint(x: 200, y: 20)
        card.mouseDown(with: try event(.leftMouseDown, at: name, in: card))
        card.mouseUp(with: try event(.leftMouseUp, at: name, in: card))
        #expect(requests == 0)
    }

    /// While an agent works on a conflict, what its owner made goes around its card
    /// (decision 68), and not around the others.
    @Test func putsAnOutlineAroundACardWhileAnAgentWorksOnIt() throws {
        let (controller, file, sides) = conflicted("<<<<<<< A\n1\n=======\n2\n>>>>>>> B\n<<<<<<< A\n3\n=======\n4\n>>>>>>> B\n")
        final class Outline: NSView {}
        controller.resolveConflict = { _ in }
        controller.makeConflictOutline = { Outline() }
        controller.show(DiffTextBuilder.build(file, sides: sides))
        controller.conflictStatus.working = [1: "Working"]
        func outlines(_ conflict: Int) -> [Outline] { controller.conflictCards[conflict]?.subviews.compactMap { $0 as? Outline } ?? [] }
        #expect(outlines(0).isEmpty && outlines(1).count == 1)
        let card = try #require(controller.conflictCards[1])
        card.layoutSubtreeIfNeeded()
        #expect(outlines(1).first?.frame == card.cardFrame)
        controller.conflictStatus.working = [:]
        #expect(outlines(1).isEmpty)
    }

    /// What's typed stays as the card is laid out again to make room for it.
    @Test func writingYourOwnLinesKeepsWhatWasTyped() throws {
        let (controller, file, sides) = conflicted()
        var requests: [ConflictRequest] = []
        controller.resolveConflict = { requests.append($0) }
        var card = ConflictCard()
        card.draft = ConflictDraft("ours\ntheirs")
        card.draftLines = 2
        controller.show(DiffTextBuilder.build(file, cards: [0: card], sides: sides))
        let view = try #require(controller.conflictCards[0])
        let editor = try #require(view.editor)
        #expect(view.buttonTitles == ["Cancel", "Keep These"])
        #expect(view.footWords == "Your own lines")
        #expect(editor.textView.string == "ours\ntheirs")

        editor.textView.insertText("new\n", replacementRange: NSRange(location: 0, length: 0))
        #expect(card.draft?.text == "new\nours\ntheirs")
        #expect(requests == [.resizeDraft(0)])
        card.draftLines = 3
        controller.show(DiffTextBuilder.build(file, cards: [0: card], sides: sides), keepingPosition: true)
        #expect(controller.conflictCards[0]?.editor === editor)

        editor.textView.cancelOperation(nil)
        #expect(requests.last == .cancelDraft(0))
        // The room for the lines ends with a row to spare.
        view.layoutSubtreeIfNeeded()
        #expect(editor.frame.height >= 4 * DiffMetrics.current.lineHeight)
    }

    /// The lines being written come into view with the buttons under them, and ⌘↩
    /// keeps them.
    @Test func whatsBeingWrittenComesIntoView() async throws {
        let long = (1...60).map { "line \($0)\n" }.joined() + "<<<<<<< A\nours\n=======\ntheirs\n>>>>>>> B\n" + (1...60).map { "line \($0)\n" }.joined()
        let (controller, file, sides) = conflicted(long)
        var requests: [ConflictRequest] = []
        controller.resolveConflict = { requests.append($0) }
        let window = window(controller)
        defer { window.close() }
        let clip = controller.scrollView.contentView
        var card = ConflictCard()
        controller.show(DiffTextBuilder.build(file, cards: [0: card], sides: sides))
        // Only the top of the card is in view.
        clip.scroll(to: NSPoint(x: 0, y: 62 * DiffMetrics.current.lineHeight - clip.bounds.height))
        let start = clip.bounds.minY
        card.draft = ConflictDraft("ours\ntheirs")
        card.draftLines = 2
        controller.show(DiffTextBuilder.build(file, cards: [0: card], sides: sides), keepingPosition: true)
        let view = try #require(controller.conflictCards[0]), editor = try #require(view.editor)
        for _ in 0..<50 where clip.bounds.minY == start { try await Task.sleep(for: .milliseconds(10)) }
        #expect(window.firstResponder === editor.textView)
        #expect(clip.bounds.minY > start)
        let bottom = clip.convert(NSPoint(x: 0, y: view.cardFrame.maxY), from: view).y
        #expect(abs(bottom - 1 - clip.bounds.maxY) <= 1)

        let press = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ))
        #expect(window.performKeyEquivalent(with: press))
        #expect(requests.last == .keepDraft(0))
    }

    /// The version that was clicked stays under the pointer when one above it folds.
    @Test func theClickedVersionStaysWhereItIs() throws {
        let long = "<<<<<<< A\n" + (1...30).map { "ours \($0)\n" }.joined() + "=======\n" + (1...30).map { "theirs \($0)\n" }.joined() + ">>>>>>> B\n"
            + (1...60).map { "line \($0)\n" }.joined()
        let (controller, file, sides) = conflicted(long)
        controller.resolveConflict = { _ in }
        controller.show(DiffTextBuilder.build(file, sides: sides))
        let clip = controller.scrollView.contentView
        let lineHeight = DiffMetrics.current.lineHeight
        clip.scroll(to: NSPoint(x: 0, y: 32 * lineHeight))
        let card = try #require(controller.conflictCards[0])
        card.send?(.toggle(0, .theirs))
        controller.show(DiffTextBuilder.build(file, cards: [0: ConflictCard(kept: .theirs)], sides: sides), keepingPosition: true)
        #expect(clip.bounds.minY == 2 * lineHeight)
    }

    /// What's on a card isn't text to edit, whichever way the pointer got there.
    @Test func theTextViewLeavesTheCursorAloneOverACard() throws {
        let (controller, file, sides) = conflicted()
        controller.resolveConflict = { _ in }
        controller.show(DiffTextBuilder.build(file, sides: sides))
        let window = window(controller)
        defer { window.close() }
        let card = try #require(controller.conflictCards[0])
        NSCursor.iBeam.set()
        text(of: controller).mouseMoved(with: try event(.mouseMoved, at: NSPoint(x: 300, y: 40), in: card))
        #expect(NSCursor.current == .arrow)
    }

    @Test func goesBackToADocumentItShowedBefore() throws {
        let one = try document()
        let two = try document("@@ -1 +1,2 @@\n a\n+b\n")
        let controller = DiffTextController()
        controller.show(one)
        controller.show(two)
        #expect(text(of: controller).string == "\n\na\nb\n")
        controller.show(one)
        #expect(text(of: controller).string == "\n\nold\nnew\n")
    }

    @Test func keepsItsPlaceInANewerCopyOfADocument() throws {
        let lines = (1...200).map { " line \($0)\n" }.joined()
        let one = try document("@@ -1,200 +1,200 @@\n" + lines)
        let two = try document("@@ -1,200 +1,200 @@\n" + lines)
        let three = try document("@@ -1,200 +1,200 @@\n" + lines)
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 400, height: 200)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(one)
        let textView = text(of: controller)
        textView.scroll(NSPoint(x: 0, y: 300))
        let position = textView.visibleRect.origin

        controller.show(two, keepingPosition: true)
        #expect(textView.visibleRect.origin == position)
        controller.show(three)
        #expect(textView.visibleRect.origin.y == 0)
    }

    // MARK: The whole file (decision 74)

    /// A file of 200 lines whose 50th and 150th changed, as git prints the
    /// whole of it and as it prints its hunks.
    func fileLine(_ number: Int) -> String {
        number == 50 || number == 150 ? "-line old\n+line new\n" : " line \(number)\n"
    }

    func wholeFile() throws -> DiffDocument {
        let text = "@@ -1,200 +1,200 @@\n" + (1...200).map(fileLine).joined()
        return DiffTextBuilder.build(try PatchParser.parse(Array(text.utf8)), layout: .inline)
    }

    func hunksOfThatFile() throws -> DiffDocument {
        try document([47, 147].map { start in "@@ -\(start),7 +\(start),7 @@\n" + (start..<start + 7).map(fileLine).joined() }.joined())
    }

    @Test func aWholeFileStartsAFewLinesAboveItsFirstChange() throws {
        let lineHeight = DiffMetrics.current.lineHeight
        let controller = controller(showing: try wholeFile())
        let textView = text(of: controller)
        // Line 50 is on the 50th row, and lines 47 to 49 show above it.
        #expect(textView.visibleRect.origin.y == 4 + 46 * lineHeight)

        // Hunks start at the top, and so does a whole file that changes near its top.
        controller.show(try hunksOfThatFile())
        #expect(textView.visibleRect.origin.y == 0)
        let early = "@@ -1,200 +1,200 @@\n line 1\n-line old\n+line new\n" + (3...200).map { " line \($0)\n" }.joined()
        controller.show(DiffTextBuilder.build(try PatchParser.parse(Array(early.utf8)), layout: .inline))
        #expect(textView.visibleRect.origin.y == 0)

        // A newer copy of the whole file stays where it was scrolled to.
        controller.show(try wholeFile())
        textView.scroll(NSPoint(x: 0, y: 300))
        controller.show(try wholeFile(), keepingPosition: true)
        #expect(textView.visibleRect.origin.y == 300)
    }

    /// The view can be asked to show a file before SwiftUI has given it a size.
    @Test func aWholeFileGoesToItsFirstChangeOnceTheViewHasASize() throws {
        let controller = DiffTextController()
        controller.show(try wholeFile())
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 200)
        controller.view.layoutSubtreeIfNeeded()
        #expect(text(of: controller).visibleRect.origin.y == 4 + 46 * DiffMetrics.current.lineHeight)

        // It only goes there once, and not each time the view changes size.
        text(of: controller).scroll(NSPoint(x: 0, y: 0))
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 300)
        controller.view.layoutSubtreeIfNeeded()
        #expect(text(of: controller).visibleRect.origin.y == 0)
    }

    @Test func staysAtTheSameLineOfTheFileWhenTheLayoutChanges() throws {
        let lineHeight = DiffMetrics.current.lineHeight
        // Four rows tall, so that the hunks' 18 rows have room to scroll.
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 4 * lineHeight)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(try hunksOfThatFile())
        let textView = text(of: controller)

        // The second hunk's band is at the top, on rows 10 and 11, with line
        // 147 under it. In the whole file, line 147 stays two rows down.
        let secondBand = try hunksOfThatFile().hunkHeaders[1]
        #expect(secondBand == 10)
        textView.scroll(NSPoint(x: 0, y: 4 + 10 * lineHeight))
        controller.show(try wholeFile(), keepingPosition: true)
        #expect(textView.visibleRect.origin.y == 4 + 145 * lineHeight)

        // Line 146 isn't in the hunks, so the hunk after it starts at the top.
        controller.show(try hunksOfThatFile(), keepingPosition: true)
        #expect(textView.visibleRect.origin.y == 4 + 10 * lineHeight)

        // A line that's in both stays exactly where it was, here with 5 points
        // of it cut off at the top: line 148, the second under the band.
        controller.show(try wholeFile(), keepingPosition: true)
        textView.scroll(NSPoint(x: 0, y: 4 + 148 * lineHeight + 5))
        controller.show(try hunksOfThatFile(), keepingPosition: true)
        #expect(textView.visibleRect.origin.y == 4 + 13 * lineHeight + 5)

        // A hunk's first line at the top brings the hunk's whole band with it,
        // rather than leaving it just out of view: line 147, whole or cut off.
        for cutOff in [0.0, 5.0] {
            controller.show(try wholeFile(), keepingPosition: true)
            textView.scroll(NSPoint(x: 0, y: 4 + 147 * lineHeight + cutOff))
            controller.show(try hunksOfThatFile(), keepingPosition: true)
            #expect(textView.visibleRect.origin.y == 4 + 10 * lineHeight)
        }

        // The first hunk at the top of the hunks is the top of them.
        controller.show(try wholeFile(), keepingPosition: true)
        textView.scroll(NSPoint(x: 0, y: 4 + 20 * lineHeight))
        controller.show(try hunksOfThatFile(), keepingPosition: true)
        #expect(textView.visibleRect.origin.y == 0)
    }

    @Test func usesTextKit1() throws {
        // Asking for the layout manager of a text view on TextKit 2 quietly
        // moves it to TextKit 1, so this looks at the other one first.
        let controller = DiffTextController()
        #expect(text(of: controller).textLayoutManager == nil)
        controller.show(try document())
        #expect(text(of: controller).textLayoutManager == nil)
    }

    @Test func cantBeEditedWhicheverDocumentItShows() throws {
        // TextKit keeps these with the layout manager, and each document has
        // its own.
        let controller = DiffTextController()
        for document in [try document(), try document("@@ -1 +1,2 @@\n a\n+b\n")] {
            controller.show(document)
            let view = text(of: controller)
            #expect(!view.isEditable)
            #expect(view.isSelectable)
            #expect(!view.isRichText)
            #expect(!view.drawsBackground)
        }
    }

    @Test func forgetsTheSelectionWithTheText() throws {
        let long = try document("@@ -1,3 +1,3 @@\n aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n-b\n+c\n d\n")
        let controller = DiffTextController()
        controller.show(long)
        text(of: controller).setSelectedRange(NSRange(location: 30, length: 10))
        controller.show(try document())
        #expect(text(of: controller).selectedRange() == NSRange(location: 0, length: 0))
    }

    @Test func knowsHowTallTheTextIs() throws {
        // Every row, without having drawn any of them.
        let lines = (0..<2000).map { "+line \($0)\n" }.joined()
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(try document("@@ -0,0 +1,2000 @@\n" + lines))
        let rows = CGFloat(2000 + HunkBand.rowCount) * DiffMetrics.current.lineHeight
        // The last line's newline makes an empty row after it, and there's a
        // little space above and below.
        #expect(abs(text(of: controller).frame.height - rows) <= DiffMetrics.current.lineHeight + 8)
    }

    // MARK: Hunks

    /// Two hunks of 20 lines each, which is taller than the view that's used here.
    func twoHunks() throws -> DiffDocument {
        let hunk = { (start: Int) in "@@ -\(start),20 +\(start),20 @@\n" + (0..<20).map { " line \(start + $0)\n" }.joined() }
        return try document(hunk(1) + hunk(40))
    }

    func controller(showing document: DiffDocument) -> DiffTextController {
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 200)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(document)
        return controller
    }

    @Test func findsTheHunkOfARow() throws {
        let document = try twoHunks()
        // Each band takes two rows, so the second starts a row after its
        // header's place in the patch.
        #expect(document.hunkHeaders == [0, 22])
        #expect(document.hunkBands.map(\.line) == [0, 21])
        #expect(document.hunkHeader(atRow: 0) == 0)
        #expect(document.hunkHeader(atRow: 21) == 0)
        #expect(document.hunkHeader(atRow: 22) == 22)
        #expect(document.hunkHeader(atRow: 43) == 22)
        #expect(document.hunkBand(atRow: 43)?.line == 21)
        #expect(document.hunkHeader(atRow: 44) == nil)
        #expect(document.hunkHeader(atRow: -1) == nil)
    }

    @Test func aRowIsWhereTheTextIsWithoutAskingForLayout() throws {
        // The button works out where a band is from its row, which is only right
        // while every line is one row of the same height.
        let document = try twoHunks()
        let controller = controller(showing: document)
        let text = text(of: controller)
        for row in document.hunkHeaders {
            let glyph = document.layoutManager.glyphIndexForCharacter(at: document.lineStarts[row])
            let fragment = document.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let top = text.textContainerOrigin.y + fragment.minY
            #expect(top == text.textContainerOrigin.y + CGFloat(row) * DiffMetrics.current.lineHeight)
            #expect(controller.hunkHeader(atTextY: top + 1) == row)
            #expect(fragment.height == DiffMetrics.current.lineHeight)
        }
    }

    @Test func theButtonShowsOnTheBandOfTheHunkUnderThePointer() throws {
        let controller = controller(showing: try twoHunks())
        // A legacy scroller takes its room from the text, so the edge of what
        // shows is the edge for the buttons. An overlay scroller has its own test.
        controller.scrollView.scrollerStyle = .legacy
        controller.scrollView.tile()
        controller.discardHunk = { _ in }
        let origin = text(of: controller).textContainerOrigin.y
        // A line of the first hunk, with its band in view.
        controller.showHunkButtons(atTextY: origin + DiffMetrics.current.lineHeight * 5)
        #expect(!controller.hunkButton.isHidden)
        #expect(controller.hunkButton.header == 0)
        // It's in the band, under its gap and over its line: the view isn't
        // flipped, and the band is the top two rows.
        let clip = controller.scrollView.contentView
        let visible = controller.view.convert(clip.bounds, from: clip)
        let content = HunkBand.content(lineHeight: DiffMetrics.current.lineHeight)
        let frame = controller.hunkButton.frame
        #expect(abs(frame.midY - (visible.maxY - origin - content.top - (content.height - 1) / 2)) <= 1)
        #expect(frame.height == 22)
        #expect(frame.maxY <= visible.maxY - origin - content.top)
        #expect(frame.minY >= visible.maxY - origin - content.top - content.height)
        #expect(abs(frame.maxX - (visible.maxX - 6)) < 1)
    }

    /// An overlay scroller draws over the text's right edge whenever the text
    /// scrolls or the pointer comes near, so the buttons stop short of it.
    @Test func theButtonsStayClearOfAnOverlayScroller() throws {
        let controller = controller(showing: try twoHunks())
        controller.scrollView.scrollerStyle = .overlay
        controller.scrollView.tile()
        controller.discardHunk = { _ in }
        controller.stageHunk = { _ in }
        let scroller = try #require(controller.scrollView.verticalScroller)
        #expect(!scroller.isHidden)
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + DiffMetrics.current.lineHeight * 5)
        let edge = controller.view.convert(scroller.frame, from: controller.scrollView).minX
        #expect(abs(controller.stagingHunkButton.frame.maxX - (edge - 6)) < 1)
        #expect(controller.hunkButton.frame.maxX < controller.stagingHunkButton.frame.minX)
    }

    /// A hunk's header starts at the view's left edge, over the line numbers, and
    /// stops before its band's buttons while they show.
    @Test func aHunksHeaderStartsAtTheViewsEdge() throws {
        let document = try twoHunks()
        let controller = controller(showing: document)
        controller.discardHunk = { _ in }
        let headers = controller.hunkHeaders.headers
        #expect(headers.map(\.label) == [document.hunkBands[0].label])
        let first = try #require(headers.first)
        #expect(first.box.minX == DiffStyle.bandInset)
        #expect(first.box.minX < controller.scrollView.frame.minX)
        #expect(first.box.height == DiffMetrics.current.lineHeight)

        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + DiffMetrics.current.lineHeight * 5)
        let shortened = try #require(controller.hunkHeaders.headers.first)
        #expect(shortened.box.maxX <= controller.hunkButton.frame.minX - 8)
        #expect(shortened.box.minY == first.box.minY)
    }

    /// The headers sit over the text in a view of their own, so they have to
    /// follow it when the view gets shorter, as it does when the window does.
    @Test func aHunksHeaderStaysOnItsBandWhenTheViewChangesHeight() throws {
        let document = try twoHunks()
        let controller = controller(showing: document)
        let text = text(of: controller)
        let lineHeight = DiffMetrics.current.lineHeight
        let onBand = text.textContainerOrigin.y + HunkBand.headingTop(lineHeight: lineHeight)
        for height in [140.0, 260.0] {
            controller.view.frame.size.height = height
            controller.view.layoutSubtreeIfNeeded()
            let header = try #require(controller.hunkHeaders.headers.first)
            #expect(controller.hunkHeaders.convert(header.box, to: text).minY == onBand)
        }
    }

    @Test func theButtonStaysAtTheEdgeAsTheTextScrollsSideways() throws {
        let long = "@@ -1 +1 @@\n-" + String(repeating: "x", count: 500) + "\n+y\n"
        let controller = controller(showing: try document(long))
        controller.discardHunk = { _ in }
        let origin = text(of: controller).textContainerOrigin.y
        controller.showHunkButtons(atTextY: origin)
        let before = controller.hunkButton.frame
        let clip = controller.scrollView.contentView
        clip.scroll(to: NSPoint(x: 400, y: 0))
        controller.showHunkButtons(atTextY: origin)
        #expect(controller.hunkButton.frame == before)
    }

    @Test func noButtonWhileTheBandIsScrolledAway() throws {
        let document = try twoHunks()
        let controller = controller(showing: document)
        controller.discardHunk = { _ in }
        let text = text(of: controller)
        let clip = controller.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: DiffMetrics.current.lineHeight * 6))
        // A line of the first hunk, whose band has gone off the top.
        controller.showHunkButtons(atTextY: text.textContainerOrigin.y + DiffMetrics.current.lineHeight * 8)
        #expect(controller.hunkButton.isHidden)
    }

    @Test func noButtonOrMenuItemWhenHunksCantBeDiscarded() throws {
        let controller = controller(showing: try twoHunks())
        let y = text(of: controller).textContainerOrigin.y + 1
        controller.showHunkButtons(atTextY: y)
        #expect(controller.hunkButton.isHidden)
        #expect(controller.hunkMenuItems(atTextY: y).isEmpty)
    }

    @Test func noButtonPastTheEndOfThePatch() throws {
        let controller = controller(showing: try document())
        controller.discardHunk = { _ in }
        controller.showHunkButtons(atTextY: 1000)
        #expect(controller.hunkButton.isHidden)
        #expect(controller.hunkMenuItems(atTextY: 1000).isEmpty)
    }

    @Test func theMenuItemTakesTheHunkUnderThePointer() throws {
        let controller = controller(showing: try twoHunks())
        var discarded: [Int] = []
        controller.discardHunk = { discarded.append($0) }
        let y = text(of: controller).textContainerOrigin.y + DiffMetrics.current.lineHeight * 30
        let item = try #require(controller.hunkMenuItems(atTextY: y).first)
        #expect(item.title == "Discard Hunk")
        _ = (item.target as? NSObject)?.perform(item.action, with: item)
        #expect(discarded == [21])
    }

    @Test func theButtonTakesTheHunkItsOn() throws {
        let controller = controller(showing: try twoHunks())
        var discarded: [Int] = []
        controller.discardHunk = { discarded.append($0) }
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + 1)
        controller.hunkButton.performClick(nil)
        // The second hunk's band is a row further down than its header is in
        // the patch, and the command gets the header's place in the patch.
        controller.scrollView.contentView.scroll(to: NSPoint(x: 0, y: DiffMetrics.current.lineHeight * 22))
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + DiffMetrics.current.lineHeight * 30)
        controller.hunkButton.performClick(nil)
        #expect(discarded == [0, 21])
    }

    @Test func theButtonFitsInABand() {
        let button = HunkButton(.discard)
        #expect(button.size.height <= HunkBand.content(lineHeight: DiffMetrics.current.lineHeight).height - 2)
        #expect(button.size.width > 30)
    }

    @Test func theButtonSaysWhatItDoes() {
        let button = HunkButton(.discard)
        #expect(button.attributedTitle.string == "Discard Hunk")
        #expect(button.accessibilityLabel() == "Discard Hunk")
        // In the color theme's red, as the app's other red buttons are.
        #expect(button.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor === HunkButton.red)
        button.command = .unstage
        #expect(button.attributedTitle.string == "Unstage Hunk")
        #expect(button.accessibilityLabel() == "Unstage Hunk")
        #expect(button.toolTip == "Unstage Hunk")
    }

    /// As the words beside a file's path in the diff panel's header do: no
    /// border, and a gray fill only while the pointer is on it.
    @Test func theButtonHasNoBorderAndFillsWithGrayUnderThePointer() throws {
        let button = HunkButton(.discard)
        #expect(button.layer?.borderWidth == 0)
        let rest = try #require(button.layer?.backgroundColor)
        button.isHovering = true
        #expect(button.layer?.borderWidth == 0)
        #expect(button.layer?.backgroundColor != rest)
        button.isHovering = false
        #expect(button.layer?.backgroundColor == rest)
    }

    @Test func stagingGoesAtTheEdgeAndDiscardingBeforeIt() throws {
        let controller = controller(showing: try twoHunks())
        // With a legacy scroller, which leaves the edge clear.
        controller.scrollView.scrollerStyle = .legacy
        controller.scrollView.tile()
        controller.discardHunk = { _ in }
        controller.stageHunk = { _ in }
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + 1)
        let discard = controller.hunkButton
        let stage = controller.stagingHunkButton
        #expect(!discard.isHidden && !stage.isHidden)
        #expect(stage.attributedTitle.string == "Stage Hunk")
        #expect(discard.header == 0 && stage.header == 0)
        let clip = controller.scrollView.contentView
        let visible = controller.view.convert(clip.bounds, from: clip)
        #expect(abs(stage.frame.maxX - (visible.maxX - 6)) < 1)
        #expect(discard.frame.maxX < stage.frame.minX)
        #expect(discard.frame.midY == stage.frame.midY)
    }

    @Test func aStagedDiffOffersOnlyUnstaging() throws {
        let controller = controller(showing: try twoHunks())
        var unstaged: [Int] = []
        controller.unstageHunk = { unstaged.append($0) }
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + 1)
        #expect(controller.hunkButton.isHidden)
        #expect(!controller.stagingHunkButton.isHidden)
        #expect(controller.stagingHunkButton.attributedTitle.string == "Unstage Hunk")
        controller.stagingHunkButton.performClick(nil)
        #expect(unstaged == [0])
        let items = controller.hunkMenuItems(atTextY: text(of: controller).textContainerOrigin.y + 1)
        #expect(items.map(\.title) == ["Unstage Hunk"])
    }

    @Test func theMenuOffersStagingBeforeDiscarding() throws {
        let controller = controller(showing: try twoHunks())
        var staged: [Int] = []
        var discarded: [Int] = []
        controller.discardHunk = { discarded.append($0) }
        controller.stageHunk = { staged.append($0) }
        let y = text(of: controller).textContainerOrigin.y + DiffMetrics.current.lineHeight * 30
        let items = controller.hunkMenuItems(atTextY: y)
        #expect(items.map(\.title) == ["Stage Hunk", "Discard Hunk"])
        for item in items {
            _ = (item.target as? NSObject)?.perform(item.action, with: item)
        }
        #expect(staged == [21])
        #expect(discarded == [21])
    }

    @Test func aButtonThatGoesAwayIsntLeftLookingHovered() throws {
        let controller = controller(showing: try twoHunks())
        controller.discardHunk = { _ in }
        controller.showHunkButtons(atTextY: text(of: controller).textContainerOrigin.y + 1)
        controller.hunkButton.isHovering = true
        // Outside a window, nothing says the pointer is inside, as once it has left.
        controller.show(try twoHunks())
        #expect(controller.hunkButton.isHidden)
        #expect(!controller.hunkButton.isHovering)
    }

    @Test func staysAsWideAsTheViewForShortLines() throws {
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(try document())
        #expect(text(of: controller).frame.width == controller.scrollView.contentSize.width)
    }

    @Test func growsAsWideAsItsLongestLine() throws {
        let controller = DiffTextController()
        controller.view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        controller.view.layoutSubtreeIfNeeded()
        controller.show(try document("@@ -0,0 +1 @@\n+" + String(repeating: "x", count: 500) + "\n"))
        #expect(text(of: controller).frame.width >= 500 * DiffMetrics.current.columnWidth)
    }
}
