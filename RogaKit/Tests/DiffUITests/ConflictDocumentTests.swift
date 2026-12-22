import AppKit
import GitCore
import Testing
@testable import DiffUI

/// How a file with conflicts shows: each conflict as a card with its versions
/// (decision 203).
struct ConflictDocumentTests {
    let sides = ConflictSides(
        ours: .init(name: "main", detail: "a17f9d3 · Add a retry button", keepTitle: "Keep main's", keptTitle: "Kept main's"),
        theirs: .init(name: "origin/main", detail: "86b3386 · Show the error", keepTitle: "Keep origin/main's", keptTitle: "Kept origin/main's")
    )

    let file = ConflictedFile.parse(Array("""
        top
        <<<<<<< HEAD
        ours
        =======
        theirs
        >>>>>>> origin/main
        middle
        <<<<<<< HEAD
        =======
        added
        >>>>>>> origin/main
        end

        """.utf8))

    func rows(_ document: DiffDocument) -> [String] {
        document.storage.string.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    func numbers(_ document: DiffDocument) -> [Int?] {
        document.lines.map(\.newNumber)
    }

    private func versions(_ document: DiffDocument, _ card: Int = 0) -> [ConflictCardLayout.Version] {
        document.conflicts?.cards[card].versions ?? []
    }

    /// The rows for a version's name and for the foot depend on how tall a row is.
    private let header = ConflictCardLayout.rowCount(ConflictCardLayout.headerHeight, DiffMetrics.current.lineHeight)
    private let foot = ConflictCardLayout.rowCount(ConflictCardLayout.footHeight, DiffMetrics.current.lineHeight)

    private func space(_ count: Int) -> [String] { Array(repeating: "", count: count) }

    @Test func showsEachConflictAsACardWithItsVersions() throws {
        let document = DiffTextBuilder.build(file, sides: sides)
        // The rows for names and the foot are empty, since what they say is drawn
        // over them.
        let first = space(header) + ["ours"] + space(header) + ["theirs"] + space(foot)
        let second = space(header) + ["No lines"] + space(header) + ["added"] + space(foot)
        #expect(rows(document) == ["top"] + first + ["middle"] + second + ["end"])
        // The numbers are the lines on disk, where the markers take lines too, and a
        // card's lines have none.
        #expect(numbers(document) == [1] + first.map { _ in nil } + [7] + second.map { _ in nil } + [12])

        let cards = try #require(document.conflicts?.cards)
        #expect(cards.map(\.conflict) == [0, 1])
        #expect(cards[0].rows == 1..<(1 + first.count))
        #expect(document.row(ofConflict: 1) == 2 + first.count)
        #expect(document.conflict(atRow: 2) == 0 && document.conflict(atRow: 0) == nil)
        #expect(versions(document).map(\.name) == ["main", "origin/main"])
        #expect(versions(document).map(\.detail) == ["a17f9d3 · Add a retry button", "86b3386 · Show the error"])
        #expect(versions(document).allSatisfy { !$0.isKept && !$0.isFolded })
        #expect(document.hasConflicts)
        #expect(document.hunkHeaders.isEmpty)
    }

    @Test func whatsKeptStaysAndTheRestFolds() {
        let document = DiffTextBuilder.build(file, cards: [0: ConflictCard(kept: .bothTheirsFirst), 1: ConflictCard(kept: .ours)], sides: sides)
        let first = space(header) + ["theirs"] + space(header) + ["ours"] + space(foot)
        let second = space(header) + ["No lines"] + space(header) + space(foot)
        #expect(rows(document) == ["top"] + first + ["middle"] + second + ["end"])
        // Kept lines are in the file in place of the markers.
        #expect(numbers(document).compactMap(\.self) == [1, 4, 5])
        #expect(versions(document).map(\.id) == [.theirs, .ours])
        #expect(versions(document, 1).map(\.isKept) == [true, false])
        #expect(versions(document, 1).map(\.isFolded) == [false, true])
        #expect(document.conflicts?.cards.map { $0.card.keptTitle(sides) } == ["Kept both, origin/main first", "Kept main's"])
    }

    @Test func aSideHasItsTintUntilSomethingsKept() throws {
        let document = DiffTextBuilder.build(file, cards: [1: ConflictCard(kept: .theirs)], sides: sides)
        let cards = try #require(document.conflicts?.cards)
        func background(_ card: Int, _ version: Int) -> NSColor? {
            document.background(ofRow: cards[card].rows.lowerBound + cards[card].versions[version].body.lowerBound)
        }
        #expect(document.background(ofRow: 0) == nil)
        #expect(background(0, 0) == ConflictColors.oursTint)
        #expect(background(0, 1) == ConflictColors.theirsTint)
        #expect(background(1, 1) == nil)
    }

    /// A version's lines stand at the top of their rows, so that the air a row has
    /// above its text goes under them (decision 140). The file's lines stand where a
    /// diff's lines do.
    @Test func standsAVersionsLinesAtTheTopOfTheirRows() throws {
        let document = DiffTextBuilder.build(file, sides: sides)
        let layoutManager = document.layoutManager
        layoutManager.ensureLayout(for: document.container)
        func baseline(ofRow row: Int) -> CGFloat {
            layoutManager.location(forGlyphAt: layoutManager.glyphIndexForCharacter(at: document.lineStarts[row])).y
        }
        let metrics = document.metrics
        #expect(metrics.air > 0)
        #expect(baseline(ofRow: 0) == metrics.baseline)
        #expect(baseline(ofRow: 1 + header) == metrics.baseline - metrics.air)
    }

    @Test func marksTheWordsEachSideChanged() {
        let file = ConflictedFile.parse(Array("<<<<<<< HEAD\nlet limit = 12\n=======\nlet limit: Int = 8\n>>>>>>> x\n".utf8))
        let base = Array("let limit = 8\n".utf8)
        func marked(_ card: ConflictCard) -> [String] {
            let document = DiffTextBuilder.build(file, cards: [0: card], sides: sides)
            return document.changedWords.map { (document.storage.string as NSString).substring(with: $0) }
        }
        #expect(marked(ConflictCard(base: base)) == ["12", ": Int"])
        // Without what they started from, there's nothing to compare with.
        #expect(marked(ConflictCard()).isEmpty)
        // Once something's kept, it's the file's own line.
        #expect(marked(ConflictCard(kept: .ours, base: base)).isEmpty)
    }

    @Test func anAgentsLinesAndYourOwnAreVersionsToo() {
        var card = ConflictCard()
        card.suggestion = .init(
            lines: Array("both\nof them\n".utf8), name: "Suggested by Claude Code", reason: "They don't overlap.",
            keepTitle: "Keep Claude Code's", keptTitle: "Kept Claude Code's"
        )
        card.own = Array("mine\n".utf8)
        var document = DiffTextBuilder.build(file, cards: [0: card], sides: sides)
        #expect(versions(document).map(\.id) == [.ours, .theirs, .suggestion, .own])
        #expect(versions(document).map(\.body.count) == [1, 1, 2, 1])
        // An agent's lines aren't checked until someone checks them.
        #expect(versions(document).allSatisfy { !$0.isKept })

        card.toggle(.suggestion)
        document = DiffTextBuilder.build(file, cards: [0: card], sides: sides)
        #expect(versions(document).map(\.isFolded) == [true, true, false, true])
        #expect(card.choice == .lines(Array("both\nof them\n".utf8)))

        // While they're being written, there's room for the lines and one more.
        card.draft = ConflictDraft("a\nb")
        card.draftLines = 2
        document = DiffTextBuilder.build(file, cards: [0: card], sides: sides)
        #expect(document.conflicts?.cards[0].draft?.count == 4)
        #expect(versions(document).map(\.id) == [.ours, .theirs, .suggestion])
    }

    @Test func aSideThatDeletedTheFileSaysSo() {
        let file = ConflictedFile.whole(ours: [], theirs: Array("one\n".utf8))
        var card = ConflictCard()
        card.isWholeFile = true
        card.oursNote = "This side deleted the file"
        #expect(rows(DiffTextBuilder.build(file, cards: [0: card], sides: sides)) == space(header) + ["This side deleted the file"] + space(header) + ["one"] + space(foot))
        // Keeping one takes the check off the other, since there's one file.
        card.toggle(.theirs)
        card.toggle(.ours)
        #expect(card.kept == .ours)
    }

    @Test func checksGoOnAndOff() {
        var card = ConflictCard()
        card.toggle(.ours)
        #expect(card.kept == .ours)
        card.toggle(.theirs)
        #expect(card.kept == .both && card.choice == .both)
        card.swap()
        #expect(card.kept == .bothTheirsFirst && card.choice == .bothTheirsFirst)
        card.toggle(.theirs)
        #expect(card.kept == .ours)
        card.toggle(.ours)
        #expect(card.kept == nil && card.choice == nil)
        // There's nothing to check where nobody wrote anything.
        card.toggle(.suggestion)
        card.toggle(.own)
        #expect(card.kept == nil)
        // A side takes the place of lines that stand alone.
        card.own = []
        card.toggle(.own)
        #expect(card.kept == .own)
        card.toggle(.theirs)
        #expect(card.kept == .theirs)
    }

    /// Each part starts where the one before it ends, whatever the font, and the foot
    /// has room for its buttons.
    @Test(arguments: [10, 14, 17, 20, 29] as [CGFloat])
    func partsFollowEachOther(lineHeight: CGFloat) {
        func rows(_ height: CGFloat) -> Int { ConflictCardLayout.rowCount(height, lineHeight) }
        let name = rows(ConflictCardLayout.headerHeight), foot = rows(ConflictCardLayout.footHeight)
        let version = { (id: ConflictVersionID, start: Int, lines: Int) in
            ConflictCardLayout.Version(
                id: id, name: "", detail: "", keepTitle: "", isKept: false, isFolded: lines == 0, header: start..<(start + name), body: (start + name)..<(start + name + lines)
            )
        }
        let versions = [version(.ours, 0, 3), version(.theirs, name + 3, 0), version(.suggestion, 2 * name + 3, 1)]
        let end = versions[2].body.upperBound
        let layout = ConflictCardLayout(conflict: 0, card: ConflictCard(), rows: 0..<(end + foot), versions: versions, foot: end..<(end + foot), hasFoot: true)
        let frames = versions.indices.map { layout.frame(of: $0, lineHeight: lineHeight) }
        #expect(frames[0].top == ConflictCardLayout.topMargin)
        #expect(frames[0].bottom == frames[1].top && frames[1].bottom == frames[2].top)
        #expect(frames[2].bottom == layout.footTop(lineHeight: lineHeight))
        #expect(frames.allSatisfy { $0.nameBottom - $0.top >= 27 })
        #expect(layout.bottom(lineHeight: lineHeight) - layout.footTop(lineHeight: lineHeight) >= 36)
    }
}
