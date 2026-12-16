/// Which of the graph's lines belong to some commits, to draw them another way:
/// faded for the commits that the checked-out branch is missing, which a pull
/// would bring in, and dashed for the ones that no remote has.
///
/// A line belongs to the commit it leads down from. So another commit's line
/// stays as it is, even into the dot of one of these, and one of these commits'
/// lines looks the same all the way to its parent's dot, whatever rows it
/// passes.
///
/// The layout doesn't say which commit a line comes from, so this follows each
/// line down from its commit, row by row, by the column it crosses each row's
/// edges in. The start of a cut line is the exception, since the commit it
/// comes from is far above and may be one of several: it belongs to these
/// commits when the one it leads to is among them.
public struct CommitLines: Sendable {
    public typealias Position = LaneLayout.Position
    public typealias Row = LaneLayout.Row

    /// The commits' lines in each row that has any, as indices into the row's
    /// `lines`.
    private var found: [Int: [Int]] = [:]

    /// No lines.
    public init() {}

    /// The lines of `commits` in the rows laid out so far.
    public init(layout: LaneLayout, commits: Set<Position>) {
        guard !commits.isEmpty else { return }
        // These are usually the newest commits, so this stops early.
        var theirs: [Int] = []
        for (index, commit) in layout.rows.enumerated() where commits.contains(commit) {
            theirs.append(index)
            if theirs.count == commits.count { break }
        }

        func isAmongThem(_ index: Int) -> Bool {
            index < layout.count && commits.contains(layout.rows[index])
        }
        // The columns where their lines cross the top edge of the row.
        var columns = Set<Int>()
        var index = 0
        var next = theirs[...]
        while index < layout.count {
            if columns.isEmpty {
                // On to the next of the commits, which can be far down. The
                // start of a cut line goes a couple of rows above its commit.
                next = next.drop { $0 < index }
                guard let commit = next.first else { break }
                index = max(index, commit - LaneLayout.cutLength)
            }
            let row = layout.row(index)
            var lines: [Int] = []
            var below = Set<Int>()
            for (number, line) in row.lines.enumerated() {
                let isTheirs = switch line.top {
                case .column(let column): columns.contains(column)
                case .commit: isAmongThem(index)
                case .cut: isAmongThem(index + LaneLayout.cutLength)
                }
                guard isTheirs else { continue }
                lines.append(number)
                if case .column(let column) = line.bottom { below.insert(column) }
            }
            if !lines.isEmpty { found[index] = lines }
            columns = below
            index += 1
        }
    }

    /// Whether there are no lines.
    public var isEmpty: Bool { found.isEmpty }

    /// The layout's row `index`, with the commits' lines marked as faded or as
    /// dashed. It has to come straight from the layout, before anything else adds
    /// lines to it.
    public func marking(_ row: Row, at index: Int, _ mark: WritableKeyPath<LaneLayout.Line, Bool>) -> Row {
        guard let lines = found[index] else { return row }
        var row = row
        for line in lines where line < row.lines.count {
            row.lines[line][keyPath: mark] = true
        }
        return row
    }
}
