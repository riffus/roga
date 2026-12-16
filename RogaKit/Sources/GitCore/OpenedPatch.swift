/// A file's patch with some of the lines its hunks leave out put back, as when
/// someone asks for the 19 unmodified lines above a hunk (decision 189).
///
/// The lines go right after the header of the hunk they come before, so a hunk
/// still starts at its header and is still what staging or discarding it takes.
public struct OpenedPatch: Sendable, Hashable {
    /// Where a hunk is, and how much of the file the patch leaves out before it.
    public struct Gap: Sendable, Hashable {
        /// The index of the hunk's header among the lines of the patch as git
        /// printed it, which is how the commands for a hunk name it.
        public var header: Int
        /// How many unmodified lines there are between this hunk and the one
        /// before it, or the start of the file.
        public var count: Int
        /// The first of those lines, by its number in the file after the change.
        public var firstLine: Int
        /// Whether those lines are among `patch`'s.
        public var isOpen = false
    }

    /// The lines to show. The text of the ones put back comes after what git
    /// printed for the hunks.
    public private(set) var patch: FilePatch
    /// One for each hunk, in order.
    public private(set) var gaps: [Gap]

    /// A patch with nothing put back.
    public init(_ patch: FilePatch) {
        self.patch = patch
        var gaps: [Gap] = []
        // The line after the hunk before, on the new side.
        var next = 1
        for (index, line) in patch.lines.enumerated() where line.kind == .hunkHeader {
            guard let hunk = PatchParser.hunkRanges(of: line.text, in: patch.bytes) else { continue }
            // With no lines on the new side, git gives the line before.
            let start = hunk.newCount == 0 ? hunk.new + 1 : hunk.new
            // A file that became another kind of file has two parts, and the
            // second starts over at its first line.
            gaps.append(Gap(header: index, count: max(0, start - next), firstLine: next))
            next = start + hunk.newCount
        }
        self.gaps = gaps
    }

    /// Puts back the lines before some hunks.
    ///
    /// - Parameters:
    ///   - hunks: Which hunks, by their place among the patch's, from 0.
    ///   - whole: The same change with every line of the file.
    public init(_ patch: FilePatch, opening hunks: Set<Int>, from whole: FilePatch) {
        self.init(patch)
        let hunks = hunks.filter { gaps.indices.contains($0) && gaps[$0].count > 0 }
        guard !hunks.isEmpty else { return }
        let offset = patch.bytes.count
        var lines: [FilePatch.Line] = []
        lines.reserveCapacity(patch.lines.count + hunks.reduce(0) { $0 + gaps[$1].count })
        var position = whole.lines.startIndex
        var hunk = 0
        for line in patch.lines {
            lines.append(line)
            guard line.kind == .hunkHeader else { continue }
            defer { hunk += 1 }
            guard hunks.contains(hunk) else { continue }
            let wanted = gaps[hunk].firstLine..<gaps[hunk].firstLine + gaps[hunk].count
            var found: [FilePatch.Line] = []
            while position < whole.lines.endIndex {
                let other = whole.lines[position]
                if let number = other.newNumber, number >= wanted.upperBound { break }
                if other.kind == .context, let number = other.newNumber, wanted.contains(number) {
                    var shifted = other
                    shifted.text = other.text.lowerBound + offset..<other.text.upperBound + offset
                    found.append(shifted)
                }
                position += 1
            }
            // The file has changed since the patch was read, so the two don't
            // go together. What's newer is on its way.
            guard found.count == wanted.count else { continue }
            gaps[hunk].isOpen = true
            lines += found
        }
        guard gaps.contains(where: \.isOpen) else { return }
        self.patch = FilePatch(bytes: patch.bytes + whole.bytes, lines: lines, isBinary: patch.isBinary)
    }
}
