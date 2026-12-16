extension CommitInfo {
    /// The body with the lines of each paragraph joined, for showing at any
    /// width, since most messages are broken at about 72 characters for a
    /// terminal.
    ///
    /// Only a break that the width explains goes, so lines that were meant to be
    /// short stay apart. So do lists, code, quotes, tables, HTML and trailers
    /// such as `Signed-off-by`.
    public var flowingBody: String {
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        let isBlank = { (line: Substring) in line.allSatisfy(\.isWhitespace) }
        var result = ""
        result.reserveCapacity(body.utf8.count)
        var width = 0
        var areTrailers = false
        var isInFence = false
        for (index, line) in lines.enumerated() {
            if index == 0 || isBlank(lines[index - 1]) {
                let paragraph = lines[index...].prefix { !isBlank($0) }
                width = min(max(paragraph.map(\.count).max() ?? 0, 60), 72)
                areTrailers = paragraph.endIndex == lines.endIndex && Self.areTrailers(paragraph)
                if index > 0 { result += "\n" }
            } else {
                let joins = !isInFence && !areTrailers && Self.wraps(lines[index - 1], onto: line, at: width)
                result += joins ? " " : "\n"
            }
            result += line
            if line.hasPrefix("```") || line.hasPrefix("~~~") { isInFence.toggle() }
        }
        return result
    }

    /// Whether a line was broken because the next one's first word didn't fit.
    ///
    /// - Parameter width: How long the paragraph's lines can get.
    private static func wraps(_ line: Substring, onto next: Substring, at width: Int) -> Bool {
        guard let last = line.last, let first = next.first, !standsAlone(line), !standsAlone(next), !startsItem(next) else { return false }
        // Chinese and Japanese have no spaces to break at, or to join with.
        guard !isWide(last), !isWide(first) else { return false }
        let length = line.count
        // Hardly anyone breaks lines as long as this, so each is a paragraph.
        guard length <= 110 else { return false }
        // People break some lines a little early, and in the middle of a
        // sentence it's still the width that did it.
        let width = first.isLowercase ? 50 : width
        return length + 1 + next.prefix { !$0.isWhitespace }.count > width
    }

    /// Whether a line means something by being on its own, whatever its length:
    /// it's indented, a heading, a quote, a table's row, HTML, a fence or a rule,
    /// or a trailer.
    private static func standsAlone(_ line: Substring) -> Bool {
        guard let first = line.first, !first.isWhitespace, !"|><".contains(first) else { return true }
        if first == "#", line.drop(while: { $0 == "#" }).first == " " { return true }
        guard line.contains(where: { $0.isLetter || $0.isNumber }), !line.hasPrefix("```"), !line.hasPrefix("~~~") else { return true }
        if line.hasPrefix("(cherry picked from commit ") { return true }
        // A word such as `Note:` starts a sentence as often as it does a
        // trailer, but not one with a hyphen.
        return isTrailer(line) && line.prefix { $0 != ":" }.contains("-")
    }

    /// Whether a line starts an item of a list, with a bullet or a number.
    private static func startsItem(_ line: Substring) -> Bool {
        if let first = line.first, "-*+•".contains(first) { return line.dropFirst().first == " " }
        let rest = line.drop(while: \.isNumber)
        return rest.count < line.count && (rest.hasPrefix(". ") || rest.hasPrefix(") "))
    }

    private static func isWide(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0x2E80...0xFFEF).contains($0.value) } ?? false
    }
}
