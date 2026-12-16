import AppKit
import GitCore
import Testing
@testable import DiffUI

/// Diffs whose bands say how many lines they leave out, and diffs with their two
/// sides beside each other (decision 189).
struct DiffSidesTests {
    private func opened(_ text: String) throws -> OpenedPatch {
        OpenedPatch(try PatchParser.parse(Array(text.utf8)))
    }

    private func rows(_ document: DiffDocument) -> [String] {
        document.storage.string.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
    }

    private static let twoHunks = """
        @@ -10,4 +10,3 @@ func one()
         ten
        -eleven
        -twelve
        +ELEVEN
         thirteen
        @@ -40,2 +39,4 @@
         forty
        +more
        +and more
         fortyone

        """

    @Test func theBandsSayWhatsLeftOut() throws {
        let document = DiffTextBuilder.build(try opened(Self.twoHunks))
        #expect(document.hunkBands.compactMap(\.gap?.words) == ["9 unmodified lines", "26 unmodified lines"])
        // Nothing of git's header, with the function it says the hunk is in.
        #expect(document.hunkBands.map(\.label) == ["", ""])
        #expect(document.hunkBands.map(\.line) == [0, 6])
        // Its fill is drawn with its words, and starts at the file's row.
        #expect(document.background(ofRow: 0) == nil)
        #expect(document.hunkBands[0].content(lineHeight: 17) == (-4, 34))
        #expect(document.hunkBands[1].content(lineHeight: 17) == (4, 26))
        #expect(document.rowCount == DiffTextBuilder.rowCount(of: try opened(Self.twoHunks), layout: .hunks, isSideBySide: false, keepsFirstGap: true))
        #expect(HunkBand.Gap(hunk: 0, count: 1, isOpen: false).words == "1 unmodified line")
    }

    /// A new file has no lines before it to say anything about.
    @Test func aNewFileHasNoBandUnlessItsButtonsNeedOne() throws {
        let patch = try opened("@@ -0,0 +1,2 @@\n+a\n+b\n")
        let bare = DiffTextBuilder.build(patch, keepsFirstGap: false)
        #expect(bare.hunkBands.isEmpty)
        #expect(rows(bare) == ["a", "b"])
        #expect(DiffTextBuilder.rowCount(of: patch, layout: .hunks, isSideBySide: false, keepsFirstGap: false) == 2)
        #expect(DiffTextBuilder.build(patch).hunkBands.count == 1)
        #expect(DiffTextBuilder.rowCount(of: patch, layout: .hunks, isSideBySide: false, keepsFirstGap: true) == 4)
    }

    @Test func bothSidesHaveTheSameRows() throws {
        let patch = try opened(Self.twoHunks)
        let (old, new) = DiffTextBuilder.buildSides(.init(patch, keepsFirstGap: true), of: patch.patch, layout: .hunks)
        #expect(rows(old) == ["", "", "ten", "eleven", "twelve", "thirteen", "", "", "forty", "", "", "fortyone"])
        #expect(rows(new) == ["", "", "ten", "ELEVEN", "", "thirteen", "", "", "forty", "more", "and more", "fortyone"])
        #expect(old.hunkBands.map(\.row) == [0, 6])
        #expect(new.hunkBands.map(\.row) == [0, 6])
        #expect(old.side == .old && new.side == .new)
        #expect(new.fillerRows == [4])
        #expect(old.fillerRows == [9, 10])
        #expect(old.rowCount == DiffTextBuilder.rowCount(of: patch, layout: .hunks, isSideBySide: true, keepsFirstGap: true))
        // A row the other side fills has no number and its own background.
        #expect(new.lines[4].newNumber == nil)
        #expect(new.background(ofRow: 4) == DiffStyle.fillerBackground)
    }

    /// The words that differ are found with both sides together, and each side
    /// marks its own.
    @Test func eachSideMarksItsOwnChangedWords() throws {
        let patch = try opened("@@ -1,2 +1,2 @@\n same here\n-let count = oldValue + 1\n+let count = newValue + 1\n")
        let (old, new) = DiffTextBuilder.buildSides(.init(patch, keepsFirstGap: false), of: patch.patch, layout: .hunks)
        let words = { (document: DiffDocument) in document.changedWords.map { (document.storage.string as NSString).substring(with: $0) } }
        #expect(words(old) == ["oldValue"])
        #expect(words(new) == ["newValue"])
    }

    @Test func theRemarkAboutANewlineStaysOnItsSide() throws {
        let patch = try opened("@@ -1 +1 @@\n-old\n\\ No newline at end of file\n+new\n")
        let (old, new) = DiffTextBuilder.buildSides(.init(patch, keepsFirstGap: false), of: patch.patch, layout: .hunks)
        #expect(rows(old) == ["old", "No newline at end of file"])
        #expect(rows(new) == ["new", ""])
    }

    @Test func aWholeFileHasSidesWithoutBands() throws {
        let patch = try PatchParser.parse(Array("@@ -1,3 +1,3 @@\n a\n-b\n+B\n c\n".utf8))
        let (old, new) = DiffTextBuilder.buildSides(.init(wholeFile: patch), of: patch, layout: .inline)
        #expect(rows(old) == ["a", "b", "c"])
        #expect(rows(new) == ["a", "B", "c"])
        #expect(DiffStackPatch(OpenedPatch(patch), layout: .inline, isSideBySide: true, keepsFirstGap: true).rowCount == 3)
        #expect(DiffStackPatch(OpenedPatch(patch), layout: .inline, isSideBySide: false, keepsFirstGap: true).rowCount == 4)
    }

    /// Finding text goes through the patches, since most files' texts aren't
    /// built, and has to agree with what the text shows.
    @Test(arguments: [false, true]) func findsTextInThePatchWhereTheTextHasIt(isSideBySide: Bool) throws {
        let patch = try opened("@@ -3,3 +3,3 @@ func more()\n more and More\n-old näme\n+no more näme\n last\n")
        let shown = DiffStackPatch(patch, layout: .hunks, isSideBySide: isSideBySide, keepsFirstGap: true)
        let matches = PatchMatch.find("MORE", in: patch.patch)
        #expect(matches.map(\.number) == [0, 1, 0])
        let rows = matches.map { shown.row(ofLineAt: $0.line) }
        #expect(rows == (isSideBySide ? [2, 2, 3] : [2, 2, 4]))
        let document = try #require(shown.text().documents.last)
        let ranges = document.ranges(of: "MORE")
        #expect(matches.map { document.index(ofMatch: $0.number, inLineAt: $0.line, among: ranges) } == [0, 1, 2])
        #expect(ranges.map { document.row(ofCharacter: $0.location) } == rows.map { $0! })
        #expect(PatchMatch.find("NÄME", in: patch.patch).count == 2)
        #expect(PatchMatch.find("", in: patch.patch).isEmpty)
    }
}
