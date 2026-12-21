/// Where history's rows for worktrees are among its commits' (decision 202):
/// each right above the commit it's on, or at the top for one that isn't on a
/// commit history has.
///
/// History has rows for a few worktrees and up to millions of commits, so this
/// keeps only the worktrees' rows and works out every commit's from them.
public struct InsertedRows: Hashable, Sendable {
    /// The worktrees' rows, from the top down.
    public private(set) var rows: [Int] = []

    /// No rows between the commits.
    public init() {}

    /// - Parameter places: The commit each row comes right above, by its
    ///   number from the top, or nil for a row before every commit. Rows come
    ///   in this order, so the ones at the top come first, and then the rest
    ///   by their commits.
    public init(above places: [Int?]) {
        var last = -1
        rows = places.enumerated().map { index, commit in
            let commit = commit ?? -1
            precondition(commit >= last, "Rows have to come in the order of their commits")
            last = commit
            return max(commit, 0) + index
        }
    }

    /// Rows for `count` worktrees, all of them before the first commit.
    public init(atTop count: Int) {
        rows = Array(0..<count)
    }

    /// How many rows there are for worktrees.
    public var count: Int { rows.count }

    /// Which of the worktrees' rows a row is, from the top, or nil for a
    /// commit's.
    public func index(ofRow row: Int) -> Int? {
        let index = firstIndex(atOrAfter: row)
        return index < rows.count && rows[index] == row ? index : nil
    }

    /// The number from the top of the commit in a row, or nil for a worktree's
    /// row.
    public func commit(atRow row: Int) -> Int? {
        index(ofRow: row) == nil ? commits(before: row) : nil
    }

    /// How many commits come before a row.
    public func commits(before row: Int) -> Int {
        row - firstIndex(atOrAfter: row)
    }

    /// The row of a commit, by its number from the top.
    public func row(ofCommit commit: Int) -> Int {
        // The rows before it are the ones above a commit up to this one.
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle] - middle <= commit { low = middle + 1 } else { high = middle }
        }
        return commit + low
    }

    /// The row that a row of `before` is in now: the same worktree's, by its
    /// place among them, or the same commit's.
    ///
    /// - Parameter worktree: The row of each of `before`'s rows for worktrees
    ///   now, by its place among them, or nil for one that has gone.
    public func moving(_ row: Int, from before: InsertedRows, worktree: (Int) -> Int?) -> Int? {
        if let index = before.index(ofRow: row) { return worktree(index) }
        return before.commit(atRow: row).map(self.row(ofCommit:))
    }

    /// The first of the worktrees' rows at or after a row.
    private func firstIndex(atOrAfter row: Int) -> Int {
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle] < row { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
