import Testing
@testable import GitCore

/// A patch whose hunks say how much of the file they leave out, and can have it
/// put back (decision 189).
struct OpenedPatchTests {
    /// Lines 20 and 60 of a file of 80 lines changed, and the first adds a line.
    private static let hunks = """
        @@ -19,3 +19,4 @@ func one()
         line 19
        -line 20
        +line twenty
        +another
         line 21
        @@ -59,3 +60,3 @@ func two()
         line 59
        -line 60
        +line sixty
         line 61

        """
    private static let whole = "@@ -1,80 +1,81 @@\n" + (1...80).map { number in
        switch number {
        case 20: "-line 20\n+line twenty\n+another\n"
        case 60: "-line 60\n+line sixty\n"
        default: " line \(number)\n"
        }
    }.joined()

    private func patch(_ text: String) throws -> FilePatch { try PatchParser.parse(Array(text.utf8)) }

    private func text(_ patch: FilePatch) -> [String] {
        patch.lines.map { String(decoding: patch.text(of: $0), as: UTF8.self) }
    }

    @Test func saysHowManyLinesComeBeforeEachHunk() throws {
        let opened = OpenedPatch(try patch(Self.hunks))
        #expect(opened.gaps.map(\.count) == [18, 37])
        #expect(opened.gaps.map(\.firstLine) == [1, 23])
        #expect(opened.gaps.map(\.header) == [0, 6])
        #expect(opened.gaps.allSatisfy { !$0.isOpen })
    }

    @Test func nothingComesBeforeAHunkAtTheStart() throws {
        #expect(OpenedPatch(try patch("@@ -0,0 +1,2 @@\n+a\n+b\n")).gaps.map(\.count) == [0])
        #expect(OpenedPatch(try patch("@@ -1,2 +0,0 @@\n-a\n-b\n")).gaps.map(\.count) == [0])
        // With no lines of context, git gives the line before the removed one.
        #expect(OpenedPatch(try patch("@@ -5 +4,0 @@\n-five\n")).gaps.map(\.count) == [4])
        // The second part is the new file, from its start.
        #expect(OpenedPatch(try patch("@@ -1,2 +0,0 @@\n-a\n-b\n@@ -0,0 +1 @@\n+target\n")).gaps.map(\.count) == [0, 0])
    }

    @Test func putsTheLinesBackAfterTheHunksHeader() throws {
        let opened = OpenedPatch(try patch(Self.hunks), opening: [1], from: try patch(Self.whole))
        #expect(opened.gaps.map(\.isOpen) == [false, true])
        #expect(opened.patch.lines.count == 11 + 37)
        let lines = text(opened.patch)
        #expect(Array(lines[7...8]) == ["line 22", "line 23"])
        #expect(lines[43] == "line 58")
        #expect(lines[44] == "line 59")
        // Each has its numbers on both sides, which are one apart by then.
        #expect(opened.patch.lines[7].oldNumber == 22)
        #expect(opened.patch.lines[7].newNumber == 23)
        // The hunks are still named by their place in what git printed.
        #expect(opened.gaps.map(\.header) == [0, 6])
    }

    @Test func putsSeveralBackAtOnce() throws {
        let opened = OpenedPatch(try patch(Self.hunks), opening: [0, 1, 7], from: try patch(Self.whole))
        #expect(opened.gaps.map(\.isOpen) == [true, true])
        #expect(text(opened.patch).filter { $0.hasPrefix("line ") && !$0.contains("t") && !$0.contains("s") }.count == 18 + 37 + 4 + 2)
    }

    /// The file can change between reading its hunks and reading all of it.
    @Test func leavesAGapClosedWhenTheWholeFileDoesntHaveItsLines() throws {
        let opened = OpenedPatch(try patch(Self.hunks), opening: [0, 1], from: try patch("@@ -1,30 +1,30 @@\n" + (1...30).map { " line \($0)\n" }.joined()))
        #expect(opened.gaps.map(\.isOpen) == [true, false])
    }
}
