/// The lines from the rows at the top of history, which stand for worktrees,
/// down to the commit that each one's `HEAD` points to (decision 176).
///
/// They're drawn over a `LaneLayout` rather than laid out with it, because a
/// worktree can go from clean to changed at any moment, and laying out all of
/// Linux again takes seconds. So no commit's dot or line moves as rows come
/// and go, and only the text of the rows a line crosses moves over for it.
///
/// Each line runs straight down in one column, which nothing else uses in the
/// rows it crosses: no other worktree's line or dot, and no commit's. That's
/// its commit's own column when it's free all the way up, as it usually is
/// over a branch's newest commit, so that the line looks like the branch going
/// on. Otherwise it's the first free one, and the line curves into the dot.
/// A line has the color of its commit's, since what's uncommitted would go on
/// that branch (decision 199). It's dashed, since a row that isn't a commit is
/// nothing a remote has (decision 190).
///
/// Like the layout's own lines, one is cut when its commit is further down than
/// `LaneLayout.longestLine`, into an arrow pointing down a couple of rows below
/// the worktree's row, and an arrow pointing up a couple of rows above the
/// commit.
public struct WorkingTreeLines: Sendable {
    public typealias Row = LaneLayout.Row
    public typealias Line = LaneLayout.Line

    /// What to draw in each row above the first commit: a row for each
    /// worktree, and then the rows that only have lines crossing them.
    public private(set) var topRows: [Row]
    /// The parts of the lines in the commits' rows that they cross.
    private var lines: [Int: [Line]] = [:]

    /// No rows above the commits.
    public init() {
        topRows = []
    }

    /// - Parameters:
    ///   - heads: The commit each worktree's `HEAD` points to, from the top
    ///     row down, or nil for one with no commit yet, whose row has no line.
    ///     One can be below the rows laid out so far, and then only its line's
    ///     start is known.
    ///   - plainRows: How many rows without a worktree come between the
    ///     worktrees' rows and the first commit.
    public init(layout: LaneLayout, heads: [LaneLayout.Position?], plainRows: Int = 0) {
        let top = heads.count + plainRows
        var columns = ColumnsInUse(layout: layout, top: top)
        topRows = Array(repeating: Row(column: 0, lines: []), count: top)
        let headRows = heads.map { $0.flatMap(layout.row(of:)) }
        // The color of a worktree's commit, or the column's own until that's
        // laid out, and for a worktree with no commit yet.
        func color(of worktree: Int, in column: Int) -> Int {
            heads[worktree].flatMap(layout.color(of:)) ?? LaneLayout.color(ofColumn: column)
        }

        // The worktrees whose lines reach their commits, the nearest first. A
        // line whose commit's own column is free gets it before the others
        // choose one, so that it doesn't depend on which others there are.
        var ownColumns: [Int: Int] = [:]
        let whole = heads.indices
            .compactMap { worktree in headRows[worktree].map { (worktree: worktree, headRow: $0) } }
            .filter { $0.headRow <= LaneLayout.longestLine }
            .sorted { ($0.headRow, $0.worktree) < ($1.headRow, $1.worktree) }
        for (worktree, headRow) in whole {
            let own = layout.row(headRow).column
            if columns.take(own, in: worktree..<top + headRow) { ownColumns[worktree] = own }
        }

        for worktree in heads.indices {
            if let headRow = headRows[worktree], headRow <= LaneLayout.longestLine {
                let crossed = worktree..<top + headRow
                let column = ownColumns[worktree] ?? columns.takeFirst(in: crossed)
                let color = color(of: worktree, in: column)
                start(worktree, in: column, color: color)
                for row in crossed.dropFirst() {
                    add(Line(top: .column(column), bottom: .column(column), color: color, isDashed: true), to: row)
                }
                add(Line(top: .column(column), bottom: .commit, color: color, isDashed: true), to: crossed.upperBound)
            } else if heads[worktree] != nil {
                // The line goes on too far to draw. Both its ends are one
                // line, so they share a color.
                let last = min(worktree + LaneLayout.cutLength, top + layout.count - 1)
                let column = columns.takeFirst(in: worktree..<last + 1)
                let color = color(of: worktree, in: column)
                start(worktree, in: column, color: color, isCut: last == worktree)
                for row in worktree...last where row > worktree {
                    add(Line(top: .column(column), bottom: row == last ? .cut(column) : .column(column), color: color, isDashed: true), to: row)
                }
                guard let headRow = headRows[worktree] else { continue }
                let end = top + headRow - LaneLayout.cutLength..<top + headRow
                let endColumn = columns.takeFirst(in: end)
                for row in end {
                    add(Line(top: row == end.lowerBound ? .cut(endColumn) : .column(endColumn), bottom: .column(endColumn), color: color, isDashed: true), to: row)
                }
                add(Line(top: .column(endColumn), bottom: .commit, color: color, isDashed: true), to: end.upperBound)
            } else {
                let column = columns.takeFirst(in: worktree..<worktree + 1)
                topRows[worktree].column = column
                topRows[worktree].color = color(of: worktree, in: column)
            }
        }
    }

    /// Starts a worktree's line at its dot.
    private mutating func start(_ worktree: Int, in column: Int, color: Int, isCut: Bool = false) {
        topRows[worktree].column = column
        topRows[worktree].color = color
        topRows[worktree].lines.append(Line(top: .commit, bottom: isCut ? .cut(column) : .column(column), color: color, isDashed: true))
    }

    /// Adds part of a line to a row, counting from the first worktree's.
    private mutating func add(_ line: Line, to row: Int) {
        if row < topRows.count {
            topRows[row].lines.append(line)
        } else {
            lines[row - topRows.count, default: []].append(line)
        }
    }

    /// A commit's row of the layout, with the parts of the lines that cross it.
    public func adding(to row: Row, at index: Int) -> Row {
        guard let lines = lines[index] else { return row }
        var row = row
        row.lines += lines
        return row
    }
}

/// Which columns are in use in each row, counting from the first worktree's:
/// by the commits' dots and lines, and by the worktrees' placed so far.
private struct ColumnsInUse {
    let layout: LaneLayout
    /// How many rows come before the first commit.
    let top: Int
    private var worktrees: [Int: Set<Int>] = [:]
    /// The commits' columns in the rows looked at so far.
    private var commits: [Int: Set<Int>] = [:]

    init(layout: LaneLayout, top: Int) {
        self.layout = layout
        self.top = top
    }

    private mutating func isFree(_ column: Int, in row: Int) -> Bool {
        if worktrees[row]?.contains(column) == true { return false }
        guard row >= top else { return true }
        if let used = commits[row] { return !used.contains(column) }
        let shown = layout.row(row - top)
        var used: Set<Int> = [shown.column]
        for line in shown.lines {
            for end in [line.top, line.bottom] {
                switch end {
                case .column(let column), .cut(let column): used.insert(column)
                case .commit: break
                }
            }
        }
        commits[row] = used
        return !used.contains(column)
    }

    /// Takes a column in every one of `rows` if it's free in all of them, and
    /// returns whether it was.
    mutating func take(_ column: Int, in rows: Range<Int>) -> Bool {
        for row in rows where !isFree(column, in: row) { return false }
        for row in rows { worktrees[row, default: []].insert(column) }
        return true
    }

    /// Takes the first column that's free in every one of `rows`.
    mutating func takeFirst(in rows: Range<Int>) -> Int {
        var column = 0
        while !take(column, in: rows) { column += 1 }
        return column
    }
}
