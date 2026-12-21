/// The lines of history's rows for worktrees, each of which is right above the
/// commit its worktree's `HEAD` points to (decision 202).
///
/// They're drawn over a `LaneLayout` rather than laid out with it, because a
/// worktree can go from clean to changed at any moment, and laying out all of
/// Linux again takes seconds. So no commit's dot or line changes as rows come
/// and go: the lines that cross into a commit's row from above cross the rows
/// above it too, straight down, and the commits below move down a row.
///
/// A worktree's line runs from its dot into its commit's. It's in the commit's
/// own column when no line crosses into the commit's row there, as over a
/// branch's newest commit, so that it looks like the branch going on.
/// Otherwise it's in the first free column, and it curves into the dot in the
/// commit's row. A line has the color of its commit's, since what's
/// uncommitted would go on that branch (decision 199). It's dashed, since a row
/// that isn't a commit is nothing a remote has (decision 190).
///
/// A row at the top, for a worktree on no commit history has, has a dot and no
/// line.
public struct WorkingTreeLines: Sendable {
    public typealias Row = LaneLayout.Row
    public typealias Line = LaneLayout.Line

    /// What the worktrees' own lines draw in each of their rows, from the top
    /// down: the row's dot, the start of its line, and the lines of the ones
    /// above it on the same commit. The commits' lines that cross the row are
    /// `crossing(above:)`'s.
    public private(set) var rows: [Row]
    /// The ends of the lines in the rows of the commits they lead to, by the
    /// commits' numbers from the top.
    private var ends: [Int: [Line]] = [:]

    /// No rows for worktrees.
    public init() {
        rows = []
    }

    /// - Parameter places: The row of the layout that each worktree's row is
    ///   right above, from the top down, or nil for one at the top, as
    ///   `InsertedRows` has them.
    public init(layout: LaneLayout, above places: [Int?]) {
        rows = places.map { place in
            Row(column: 0, color: place.map { layout.row($0).color } ?? LaneLayout.color(ofColumn: 0), lines: [])
        }
        var start = 0
        while start < places.count {
            guard let commit = places[start] else {
                start += 1
                continue
            }
            var end = start + 1
            while end < places.count, places[end] == commit { end += 1 }
            lead(start..<end, into: commit, of: layout)
            start = end
        }
    }

    /// Draws the lines of the rows above one commit down into its dot.
    private mutating func lead(_ worktrees: Range<Int>, into commit: Int, of layout: LaneLayout) {
        let below = layout.row(commit)
        var used = Set(below.lines.compactMap(Self.columnAtTop))
        for worktree in worktrees {
            let column = used.contains(below.column) ? (0...).first { !used.contains($0) }! : below.column
            used.insert(column)
            let color = below.color
            rows[worktree].column = column
            rows[worktree].lines.append(Line(top: .commit, bottom: .column(column), color: color, isDashed: true))
            for lower in worktree + 1..<worktrees.upperBound {
                rows[lower].lines.append(Line(top: .column(column), bottom: .column(column), color: color, isDashed: true))
            }
            ends[commit, default: []].append(Line(top: .column(column), bottom: .commit, color: color, isDashed: true))
        }
    }

    /// A commit's row of the layout, with the ends of the worktrees' lines that
    /// lead into its dot.
    public func adding(to row: Row, at index: Int) -> Row {
        guard let ends = ends[index] else { return row }
        var row = row
        row.lines += ends
        return row
    }

    /// The lines that cross the rows right above a commit's: the ones that
    /// cross into its row from above, straight up, each as it's drawn there,
    /// faded or dashed.
    ///
    /// - Parameter row: The commit's row of the layout, marked as it's drawn,
    ///   before `adding(to:at:)` adds the worktrees' lines to it.
    public static func crossing(above row: Row) -> [Line] {
        var seen = Set<Int>()
        return row.lines.compactMap { line in
            guard let column = columnAtTop(line), seen.insert(column).inserted else { return nil }
            var straight = line
            straight.top = .column(column)
            straight.bottom = .column(column)
            return straight
        }
    }

    /// The column a line crosses its row's top edge in, if it does.
    private static func columnAtTop(_ line: Line) -> Int? {
        if case .column(let column) = line.top { column } else { nil }
    }
}
