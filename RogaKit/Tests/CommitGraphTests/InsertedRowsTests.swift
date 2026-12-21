import Testing
@testable import CommitGraph

struct InsertedRowsTests {
    @Test func noRowsLeavesEveryCommitInItsOwn() {
        let rows = InsertedRows()
        #expect(rows.count == 0)
        #expect(rows.commit(atRow: 5) == 5)
        #expect(rows.row(ofCommit: 5) == 5)
        #expect(rows.index(ofRow: 0) == nil)
    }

    /// Two at the top, one right above the third commit and two above the
    /// sixth.
    @Test func rowsGoRightAboveTheirCommits() {
        let rows = InsertedRows(above: [nil, nil, 2, 5, 5])
        #expect(rows.rows == [0, 1, 4, 8, 9])
        #expect((0..<12).map(rows.commit(atRow:)) == [nil, nil, 0, 1, nil, 2, 3, 4, nil, nil, 5, 6])
        #expect((0..<7).map(rows.row(ofCommit:)) == [2, 3, 5, 6, 7, 10, 11])
        #expect((0..<12).map(rows.index(ofRow:)) == [0, 1, nil, nil, 2, nil, nil, nil, 3, 4, nil, nil])
        #expect((0..<12).map(rows.commits(before:)) == [0, 0, 0, 1, 2, 2, 3, 4, 5, 5, 5, 6])
    }

    @Test func rowsAtTheTopComeBeforeEveryCommit() {
        #expect(InsertedRows(atTop: 3) == InsertedRows(above: [nil, nil, nil]))
        #expect(InsertedRows(atTop: 3).row(ofCommit: 0) == 3)
        // One above the first commit is in the same place.
        #expect(InsertedRows(above: [0]).rows == InsertedRows(atTop: 1).rows)
    }

    /// A commit's row and a worktree's move to where they are now.
    @Test func movingKeepsEachRowOnWhatItWasOn() {
        let before = InsertedRows(above: [1])
        let after = InsertedRows(above: [nil, 3])
        // The worktree's row is the second one now, above the fourth commit.
        func worktree(_ index: Int) -> Int? { [4][index] }
        #expect((0..<6).map { after.moving($0, from: before, worktree: worktree) } == [1, 4, 2, 3, 5, 6])
        // A worktree whose row has gone has nowhere to move to.
        #expect(after.moving(1, from: before) { _ in nil } == nil)
    }
}
