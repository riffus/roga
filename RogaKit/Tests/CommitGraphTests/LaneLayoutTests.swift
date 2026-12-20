import Foundation
import GitCore
import TestSupport
import Testing
@testable import CommitGraph

@Suite(.timeLimit(.minutes(1)))
struct LaneLayoutTests {
    typealias Line = LaneLayout.Line

    @Test(arguments: Fixture.History.allCases, [HistoryOrder.Sort.date, .topological])
    func joinsEveryCommitToItsParents(_ history: Fixture.History, _ sort: HistoryOrder.Sort) async throws {
        let repository = try await history.repository()
        let graph = try await history.graph()
        var cuts = 0
        for names in HistoryOrderTests.tipSets {
            let tips = try await resolve(names, in: repository).map { try #require(graph.position(of: $0)) }
            var order = try HistoryOrder(graph: graph, tips: tips, sort: sort)
            let rows = try order.next(Int.max)
            var layout = LaneLayout(graph: graph)
            try layout.append(rows, isComplete: true)
            #expect(layout.rows == rows)
            cuts += try checkLines(layout, names: names)
        }
        // The fixture has lines long enough to be cut.
        #expect(cuts > 0)
    }

    /// Lanes only move left, so a first parent is never to the right of its
    /// child unless the line between them was cut.
    @Test(arguments: [HistoryOrder.Sort.date, .topological])
    func keepsFirstParentsInTheirColumnOrToTheLeft(_ sort: HistoryOrder.Sort) async throws {
        let repository = try await Fixture.History.single.repository()
        let graph = try await Fixture.History.single.graph()
        let names = HistoryOrderTests.tipSets[4]
        let tips = try await resolve(names, in: repository).map { try #require(graph.position(of: $0)) }
        var order = try HistoryOrder(graph: graph, tips: tips, sort: sort)
        let rows = try order.next(Int.max)
        var layout = LaneLayout(graph: graph)
        try layout.append(rows, isComplete: true)

        var rowOf: [CommitGraph.Position: Int] = [:]
        for (row, commit) in rows.enumerated() {
            rowOf[commit] = row
        }
        var checked = 0
        for (row, commit) in rows.enumerated() {
            guard let parent = try graph.parent(of: commit, at: 0), let parentRow = rowOf[parent],
                  parentRow - row <= LaneLayout.longestLine
            else { continue }
            #expect(layout.row(parentRow).column <= layout.row(row).column)
            checked += 1
        }
        #expect(checked > rows.count / 2)
    }

    @Test func laysOutInBatches() async throws {
        let repository = try await Fixture.History.chain.repository()
        let graph = try await Fixture.History.chain.graph()
        let tips = try await resolve(HistoryOrderTests.tipSets[4], in: repository).map { try #require(graph.position(of: $0)) }
        var order = try HistoryOrder(graph: graph, tips: tips, sort: .date)
        let rows = try order.next(Int.max)
        var all = LaneLayout(graph: graph)
        try all.append(rows, isComplete: true)
        var batched = LaneLayout(graph: graph)
        var laidOut = 0
        for start in stride(from: 0, to: rows.count, by: 7) {
            let end = min(start + 7, rows.count)
            let range = try batched.append(rows[start..<end], isComplete: end == rows.count)
            #expect(range == laidOut..<batched.count)
            laidOut = batched.count
        }
        #expect(batched.rows == rows)
        #expect(batched.width == all.width)
        #expect(rows.indices.map(batched.row) == rows.indices.map(all.row))
    }

    /// A row waits for the rows below it that could hold the other ends of
    /// its lines.
    @Test func laysOutRowsOnceTheRowsBelowAreKnown() throws {
        let graph = try CommitGraph(format: .sha1).adding(chain(1...300))
        let positions = try (1...300).reversed().map { try #require(graph.position(of: id($0))) }
        var layout = LaneLayout(graph: graph)
        #expect(try layout.append(positions[0..<50], isComplete: false) == 0..<0)
        #expect(try layout.append(positions[50..<150], isComplete: false) == 0..<50)
        #expect(layout.rows == Array(positions[0..<50]))
        #expect(try layout.append(positions[150...], isComplete: true) == 50..<300)
    }

    /// A branch that leaves the main line and merges back keeps its own
    /// column, in its own color, down to the commit they share, and comes into
    /// that commit's dot from the right, whichever of them is drawn first.
    @Test(arguments: [true, false])
    func runsABranchDownToTheCommitItLeftFrom(branchFirst: Bool) throws {
        // merge has parents a and b, which both have the parent base.
        let (graph, merge, a, b, base) = try branchAndMerge()
        var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: [merge]))
        try layout.append(branchFirst ? [merge, b, a, base] : [merge, a, b, base], isComplete: true)
        try checkLines(layout, names: ["branch and merge"])

        #expect(layout.width == 2)
        #expect(layout.row(0) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .commit, bottom: .column(0), color: 0),
            Line(top: .commit, bottom: .column(1), color: 1),
        ]))
        let (mainRow, branchRow) = branchFirst ? (2, 1) : (1, 2)
        #expect(layout.row(mainRow) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(1), bottom: .column(1), color: 1),
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
        ]))
        #expect(layout.row(branchRow) == LaneLayout.Row(column: 1, color: 1, lines: [
            Line(top: .column(0), bottom: .column(0), color: 0),
            Line(top: .column(1), bottom: .commit, color: 1),
            Line(top: .commit, bottom: .column(1), color: 1),
        ]))
        #expect(layout.row(3) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .column(1), bottom: .commit, color: 1),
        ]))
    }

    /// Two merges of one commit, with a branch between them that leaves from
    /// it: each line runs down its own column to that commit, in its own
    /// color, rather than one joining another's column above it.
    @Test func runsEveryLineDownToItsParent() throws {
        // 8 merges 4 and 7. 7 merges 6 and 2, the way a branch brings in the
        // main line. 4 merges 2 and 3, whose branch left from 2. 5 and 6 are
        // the first branch, which left from 1.
        let graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2, parents: [1]), commit(3, parents: [2]), commit(4, parents: [2, 3]),
            commit(5, parents: [1]), commit(6, parents: [5]), commit(7, parents: [6, 2]), commit(8, parents: [4, 7]),
        ])
        let layout = try laidOut([8, 7, 6, 5, 4, 3, 2, 1], in: graph, main: 8)
        try checkLines(layout, names: ["two merges of one commit"])

        #expect(layout.width == 4)
        #expect((0..<8).map { layout.row($0).column } == [0, 1, 1, 1, 0, 3, 0, 0])
        #expect((0..<8).map { layout.row($0).color } == [0, 1, 1, 1, 0, 3, 0, 0])
        // The line that brings in 2 stays in the third column past 4, and
        // 3's branch takes the fourth.
        #expect(layout.row(4) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(1), bottom: .column(1), color: 1),
            Line(top: .column(2), bottom: .column(2), color: 2),
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
            Line(top: .commit, bottom: .column(3), color: 3),
        ]))
        // Both come into 2's dot from the right.
        #expect(layout.row(6) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(1), bottom: .column(1), color: 1),
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
            Line(top: .column(2), bottom: .commit, color: 2),
            Line(top: .column(3), bottom: .commit, color: 3),
        ]))
        #expect(layout.row(7) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .column(1), bottom: .commit, color: 1),
        ]))
    }

    /// A line longer than the longest one drawn ends in an arrow two rows
    /// below the child, and starts again two rows above the parent, in the
    /// same color. The main line steps left once the arrow's column is free,
    /// and keeps its color.
    @Test func cutsLongLines() throws {
        // A main line of 150 commits, and a branch from its first commit.
        let graph = try CommitGraph(format: .sha1).adding(chain(1...150) + [commit(1000, parents: [1])])
        let positions = try ([1000] + (1...150).reversed()).map { try #require(graph.position(of: id($0))) }
        var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: [positions[1]]))
        try layout.append(positions, isComplete: true)

        #expect(layout.row(0) == LaneLayout.Row(column: 0, color: 7, lines: [
            Line(top: .commit, bottom: .column(0), color: 7),
        ]))
        #expect(layout.row(1) == LaneLayout.Row(column: 1, color: 0, lines: [
            Line(top: .column(0), bottom: .column(0), color: 7),
            Line(top: .commit, bottom: .column(1), color: 0),
        ]))
        #expect(layout.row(2) == LaneLayout.Row(column: 1, color: 0, lines: [
            Line(top: .column(1), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(1), color: 0),
            Line(top: .column(0), bottom: .cut(0), color: 7),
        ]))
        #expect(layout.row(3) == LaneLayout.Row(column: 1, color: 0, lines: [
            Line(top: .column(1), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
        ]))
        #expect(layout.row(4) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
        ]))
        #expect(layout.row(148) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
            Line(top: .cut(1), bottom: .column(1), color: 7),
        ]))
        #expect(layout.row(149) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(1), bottom: .column(1), color: 7),
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .commit, bottom: .column(0), color: 0),
        ]))
        #expect(layout.row(150) == LaneLayout.Row(column: 0, color: 0, lines: [
            Line(top: .column(0), bottom: .commit, color: 0),
            Line(top: .column(1), bottom: .commit, color: 7),
        ]))
        #expect(layout.width == 2)
    }

    /// A lane steps left, one column a row, into a column that frees up, and
    /// keeps its color.
    @Test func closesGapsLeftByLinesThatEnd() throws {
        // Three lines side by side. The left one ends first, and the other
        // two step left in turn.
        let graph = try CommitGraph(format: .sha1).adding(chain(1...3) + chain(11...15) + chain(21...25))
        let numbers = [3, 15, 25, 2, 14, 24, 1, 13, 23, 12, 22, 11, 21]
        let positions = try numbers.map { try #require(graph.position(of: id($0))) }
        var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: [positions[0]]))
        try layout.append(positions, isComplete: true)
        try checkLines(layout, names: ["gaps"])
        #expect(positions.indices.map { layout.row($0).column } == [0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 0, 1])
        #expect(positions.indices.map { layout.row($0).color } == [0, 1, 2, 0, 1, 2, 0, 1, 2, 1, 2, 1, 2])
        #expect(layout.row(7) == LaneLayout.Row(column: 1, color: 1, lines: [
            Line(top: .column(2), bottom: .column(2), color: 2),
            Line(top: .column(1), bottom: .commit, color: 1),
            Line(top: .commit, bottom: .column(0), color: 1),
        ]))
        #expect(layout.row(8) == LaneLayout.Row(column: 2, color: 2, lines: [
            Line(top: .column(0), bottom: .column(0), color: 1),
            Line(top: .column(2), bottom: .commit, color: 2),
            Line(top: .commit, bottom: .column(1), color: 2),
        ]))
        #expect(layout.width == 3)
    }

    /// A new lane that's no branch's takes its column's color unless a lane
    /// beside it already has that color, which happens once lanes have
    /// stepped left.
    @Test func givesANewLaneAColorItsNeighborsDontHave() throws {
        // Three lines side by side. The left one ends, the other two step
        // left, and an unrelated commit takes the third column.
        let graph = try CommitGraph(format: .sha1).adding(
            chain(1...2) + chain(11...13) + chain(21...23) + [commit(31)]
        )
        let layout = try laidOut([2, 13, 23, 1, 12, 22, 31, 11, 21], in: graph, main: 2)
        try checkLines(layout, names: ["a new lane beside one that stepped left"])
        #expect((0..<9).map { layout.row($0).column } == [0, 1, 2, 0, 1, 2, 2, 0, 1])
        #expect(layout.row(6).color == 3)
        #expect((0..<9).map { layout.row($0).color } == [0, 1, 2, 0, 1, 2, 3, 1, 2])
    }

    /// A lane doesn't step left into a column that something else in the row
    /// touches, and the end of a cut line never steps.
    @Test func stepsLeftOnlyWhereNothingElseEnds() throws {
        // The main line ends, leaving the first column free. Then the line
        // from a dot steps left into it, past another line that waits for
        // the same parent.
        var graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2, parents: [1]), commit(3), commit(4, parents: [3]),
            commit(5, parents: [3]), commit(6, parents: [5]),
        ])
        var layout = try laidOut([2, 6, 4, 1, 5, 3], in: graph, main: 2)
        try checkLines(layout, names: ["the line from a dot steps left"])
        #expect(layout.row(4) == LaneLayout.Row(column: 1, color: 1, lines: [
            Line(top: .column(2), bottom: .column(2), color: 2),
            Line(top: .column(1), bottom: .commit, color: 1),
            Line(top: .commit, bottom: .column(0), color: 1),
        ]))
        #expect(layout.row(5) == LaneLayout.Row(column: 0, color: 1, lines: [
            Line(top: .column(0), bottom: .commit, color: 1),
            Line(top: .column(2), bottom: .commit, color: 2),
        ]))

        // The same, but the lane on the left steps first, and the line from
        // the dot can't follow it into the column it leaves in the same row.
        graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2, parents: [1]), commit(3), commit(4, parents: [3]),
            commit(5, parents: [3]), commit(6, parents: [5]),
        ])
        layout = try laidOut([2, 4, 6, 1, 5, 3], in: graph, main: 2)
        try checkLines(layout, names: ["a lane steps left beside a dot"])
        #expect(layout.row(4) == LaneLayout.Row(column: 2, color: 2, lines: [
            Line(top: .column(2), bottom: .commit, color: 2),
            Line(top: .commit, bottom: .column(2), color: 2),
            Line(top: .column(1), bottom: .column(0), color: 1),
        ]))

        // A line is cut where the column on its left is free.
        graph = try CommitGraph(format: .sha1).adding(
            [commit(1), commit(2, parents: [1]), commit(3), commit(4, parents: [3]), commit(5, parents: [4])]
                + chain(101...210)
        )
        layout = try laidOut([2, 5, 1, 4] + Array((101...210).reversed()) + [3], in: graph, main: 2)
        try checkLines(layout, names: ["a cut line next to a free column"])
        #expect(layout.row(3) == LaneLayout.Row(column: 1, color: 1, lines: [
            Line(top: .column(1), bottom: .commit, color: 1),
            Line(top: .commit, bottom: .column(1), color: 1),
        ]))
    }

    /// The arrow that starts a cut line never sits on the dot of its row,
    /// even when the dot's column is the leftmost one free.
    @Test func keepsArrowsOffDots() throws {
        // A main line of 150 commits, a branch whose parent is far below,
        // and an unrelated commit.
        let graph = try CommitGraph(format: .sha1).adding(
            chain(1...150) + [commit(2000), commit(1000, parents: [2000]), commit(3000)]
        )
        let numbers = [150, 1000] + Array((1...149).reversed()) + [3000, 2000]
        var layout = LaneLayout(graph: graph)
        try layout.append(try numbers.map { try #require(graph.position(of: id($0))) }, isComplete: true)
        #expect(try checkLines(layout, names: ["arrows and dots"]) == 1)
        #expect(layout.row(150).column == 0)
        #expect(layout.row(150).lines.contains { $0.top == .cut(1) && $0.bottom == .column(1) })
    }

    /// An arrow that starts a cut line never meets one that ends another.
    @Test func keepsArrowsApart() throws {
        // A main line of 200 commits, with two branches whose parents are far
        // below. The first branch's parent comes two rows after the second
        // branch's line is cut.
        let graph = try CommitGraph(format: .sha1).adding(chain(1...200) + [
            commit(2001), commit(2002), commit(1000, parents: [2001]), commit(1001, parents: [2002]),
        ])
        let numbers = [200, 1001] + Array((101...199).reversed()) + [1000, 100, 99, 98, 2002]
            + Array((1...97).reversed()) + [2001]
        var layout = LaneLayout(graph: graph)
        try layout.append(try numbers.map { try #require(graph.position(of: id($0))) }, isComplete: true)
        #expect(try checkLines(layout, names: ["two arrows"]) == 2)
        #expect(layout.row(103).lines.contains { $0.top == .column(1) && $0.bottom == .cut(1) })
        #expect(layout.row(103).lines.contains { $0.top == .cut(2) && $0.bottom == .column(2) })
    }

    /// Columns that free up are used again, from the left.
    @Test func usesFreeColumnsAgain() throws {
        // Two unrelated roots, then a commit with no relation to either.
        let graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2), commit(3, parents: [1]), commit(4, parents: [2]), commit(5),
        ])
        let positions = try [3, 4, 1, 2, 5].map { try #require(graph.position(of: id($0))) }
        var layout = LaneLayout(graph: graph)
        try layout.append(positions, isComplete: true)
        #expect(positions.indices.map { layout.row($0).column } == [0, 1, 0, 1, 0])
        #expect(layout.width == 2)
    }

    @Test func listsAParentOnce() throws {
        let graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2), commit(3, parents: [1, 2, 1, 2]),
        ])
        let positions = try [3, 2, 1].map { try #require(graph.position(of: id($0))) }
        var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: [positions[0]]))
        try layout.append(positions, isComplete: true)
        #expect(layout.row(0).lines == [
            Line(top: .commit, bottom: .column(0), color: 0),
            Line(top: .commit, bottom: .column(1), color: 1),
        ])
    }

    // MARK: - Branches' colors

    /// The default branch's line is one color from its newest commit down, in
    /// whichever column it is, and a branch made from it changes color where it
    /// left (decision 199).
    @Test func theDefaultBranchHasAColorOfItsOwn() throws {
        // main is 1 to 3, and 11 and 12 go on from it in the first column.
        let graph = try CommitGraph(format: .sha1).adding(chain(1...3) + [commit(11, parents: [3]), commit(12, parents: [11])])
        let layout = try laidOut([12, 11, 3, 2, 1], in: graph, main: 3, names: [12: "feature"])
        try checkLines(layout, names: ["a branch ahead of the default one"])
        let feature = LaneLayout.color(ofBranch: "feature")
        #expect((0..<5).map { layout.row($0).column } == [0, 0, 0, 0, 0])
        #expect((0..<5).map { layout.row($0).color } == [feature, feature, 0, 0, 0])
        // The branch's line comes into main's newest commit in its own color.
        #expect(layout.row(2).lines == [
            Line(top: .column(0), bottom: .commit, color: feature),
            Line(top: .commit, bottom: .column(0), color: 0),
        ])
        #expect(layout.color(of: try #require(graph.position(of: id(11)))) == feature)
        #expect(layout.color(of: try #require(graph.position(of: id(2)))) == 0)
    }

    /// The default branch's newest commits here and on the remote are both on
    /// its line, when one is behind the other and when each has its own.
    @Test func theDefaultBranchIsOneColorHereAndOnTheRemote() throws {
        let graph = try CommitGraph(format: .sha1).adding(chain(1...4) + [commit(21, parents: [2])])
        let position = { (number: Int) in try #require(graph.position(of: id(number))) }
        for (tips, rows, expected) in [([2, 4], [4, 3, 2, 1], [0, 0, 0, 0]), ([21, 4], [4, 21, 3, 2, 1], [0, 0, 0, 0, 0])] {
            var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: try tips.map(position)))
            try layout.append(try rows.map(position), isComplete: true)
            try checkLines(layout, names: ["the default branch and its upstream"])
            #expect(rows.indices.map { layout.row($0).color } == expected)
        }
    }

    /// Only the default branch's own line has its color: not the line that
    /// brings it into another branch, nor a first column with another in it.
    @Test func noOtherLineHasTheDefaultBranchsColor() throws {
        // 12 merges main's newest commit, 3, into a branch from 2.
        let graph = try CommitGraph(format: .sha1).adding(chain(1...3) + [commit(11, parents: [2]), commit(12, parents: [11, 3])])
        let layout = try laidOut([12, 3, 11, 2, 1], in: graph, main: 3, names: [3: "main", 12: "feature"])
        try checkLines(layout, names: ["main merged into a branch"])
        #expect(layout.row(0).lines.allSatisfy { $0.color != 0 })
        #expect(layout.row(1).color == 0)
        #expect(layout.row(1).lines.first { $0.bottom == .commit }?.color != 0)
        // Without a default branch, nothing has it.
        let none = try laidOut([12, 3, 11, 2, 1], in: graph)
        #expect((0..<5).allSatisfy { none.row($0).color != 0 && none.row($0).lines.allSatisfy { $0.color != 0 } })
    }

    /// A branch made from another has its own color down to the other's newest
    /// commit, and a merged branch has its color from the merge down.
    @Test func eachBranchHasTheColorItsNamePicks() throws {
        // 22 is the newest of b, made from a's newest, 12. a was merged into
        // main in 4.
        let graph = try CommitGraph(format: .sha1).adding(
            chain(1...3) + [commit(11, parents: [1]), commit(12, parents: [11]), commit(4, parents: [3, 12]), commit(22, parents: [12])]
        )
        let (a, b) = (LaneLayout.color(ofBranch: "feed-retries"), LaneLayout.color(ofBranch: "storm-digest"))
        #expect(a != b)
        let layout = try laidOut([4, 22, 12, 11, 3, 2, 1], in: graph, main: 4, names: [12: "feed-retries", 22: "storm-digest"])
        try checkLines(layout, names: ["a branch on another"])
        #expect((0..<7).map { layout.row($0).color } == [0, b, a, a, 0, 0, 0])
        #expect(layout.row(0).lines.contains { $0.top == .commit && $0.color == a })
    }

    /// Two branches side by side whose names pick one color don't share it,
    /// and the one drawn first keeps it.
    @Test func twoBranchesSideBySideDiffer() throws {
        let names = (0...).lazy.map { "branch-\($0)" }
        let color = LaneLayout.color(ofBranch: "branch-0")
        let other = try #require(names.dropFirst().first { LaneLayout.color(ofBranch: $0) == color })
        let graph = try CommitGraph(format: .sha1).adding(chain(1...2) + [commit(11, parents: [1]), commit(12, parents: [1])])
        let layout = try laidOut([2, 11, 12, 1], in: graph, main: 2, names: [11: "branch-0", 12: other])
        try checkLines(layout, names: ["two branches that pick one color"])
        #expect(layout.row(1).color == color)
        #expect(layout.row(2).color != color)
        #expect(layout.row(2).color != 0)
    }

    /// A branch keeps its color when another comes and goes, unless the two
    /// are side by side with one color. These names pick different ones.
    @Test func aBranchKeepsItsColorWhenAnotherArrives() throws {
        let graph = try CommitGraph(format: .sha1).adding(chain(1...2) + [commit(11, parents: [1]), commit(12, parents: [1])])
        let before = try laidOut([2, 11, 1], in: graph, main: 2, names: [11: "feed-retries"])
        let after = try laidOut([2, 12, 11, 1], in: graph, main: 2, names: [11: "feed-retries", 12: "storm-digest"])
        #expect(before.row(1).column != after.row(2).column)
        #expect(before.row(1).color == after.row(2).color)
    }

    /// Every name picks one of the colors that aren't the default branch's, and
    /// the same one in every launch.
    @Test func aNamePicksAColorThatStays() {
        let colors = (0..<200).map { LaneLayout.color(ofBranch: "tm/branch-\($0)") }
        #expect(Set(colors) == Set(1..<LaneLayout.colors))
        #expect(LaneLayout.color(ofBranch: "main") == 7)
        #expect((0..<16).map(LaneLayout.color(ofColumn:)) == [7, 1, 2, 3, 4, 5, 6, 7, 1, 2, 3, 4, 5, 6, 7, 1])
    }

    /// In a whole history, the default branch's color is on its line of first
    /// parents and nowhere else.
    @Test(arguments: Fixture.History.allCases, [HistoryOrder.Sort.date, .topological])
    func onlyTheDefaultBranchsFirstParentsHaveItsColor(_ history: Fixture.History, _ sort: HistoryOrder.Sort) async throws {
        let repository = try await history.repository()
        let graph = try await history.graph()
        let names = HistoryOrderTests.tipSets[4]
        let tips = try await resolve(names, in: repository).map { try #require(graph.position(of: $0)) }
        let main = try #require(zip(names, tips).first { $0.0 == "main" }?.1)
        var order = try HistoryOrder(graph: graph, tips: tips, sort: sort)
        let rows = try order.next(Int.max)
        let branches = LaneLayout.Branches(main: [main], names: Dictionary(zip(tips, names), uniquingKeysWith: { first, _ in first }))
        var layout = LaneLayout(graph: graph, branches: branches)
        try layout.append(rows, isComplete: true)
        try checkLines(layout, names: names)

        var onMain: Set<CommitGraph.Position> = []
        var next: CommitGraph.Position? = main
        while let commit = next {
            onMain.insert(commit)
            next = try graph.parent(of: commit, at: 0)
        }
        #expect(onMain.count > 1)
        for (index, commit) in rows.enumerated() {
            #expect((layout.row(index).color == LaneLayout.mainColor) == onMain.contains(commit), "row \(index)")
        }
    }

    /// Reading the branches from refs: a branch here goes before a remote's,
    /// and a remote's goes by its name there.
    @Test func readsBranchesFromRefs() throws {
        let graph = try CommitGraph(format: .sha1).adding(chain(1...5))
        func ref(_ name: String, _ number: Int, upstream: String? = nil, symbolicTarget: String? = nil) -> Ref {
            Ref(name: name, target: id(number), symbolicTarget: symbolicTarget, upstream: upstream)
        }
        let refs = RefList(refs: [
            ref("refs/heads/fix", 4),
            ref("refs/heads/main", 1, upstream: "refs/remotes/origin/main"),
            ref("refs/remotes/origin/HEAD", 2, symbolicTarget: "refs/remotes/origin/main"),
            ref("refs/remotes/origin/early", 4),
            ref("refs/remotes/origin/main", 2),
            ref("refs/remotes/origin/tm/fix", 3),
            ref("refs/tags/v1", 5),
        ])
        let branches = LaneLayout.Branches(refs, in: graph)
        let position = { (number: Int) in try #require(graph.position(of: id(number))) }
        #expect(branches.main == [try position(1), try position(2)])
        #expect(branches.names == [
            try position(1): "main", try position(2): "main", try position(3): "tm/fix", try position(4): "fix",
        ])
    }

    // MARK: - Helpers

    /// Checks that the lines of every row continue in the next one, in the
    /// same color as they crossed into it, and that following the lines down from each commit's dot
    /// reaches its parents: directly when they're close, and through an arrow
    /// when they're far enough below for the line to be cut. A line that ends
    /// at a dot comes from above it or from the right. A commit with a child
    /// that far above gets a line that starts at an arrow. Returns how many
    /// lines were cut.
    @discardableResult
    private func checkLines(_ layout: LaneLayout, names: [String]) throws -> Int {
        let graph = layout.graph
        let rows = layout.rows
        let drawn = rows.indices.map(layout.row)
        var rowOf: [CommitGraph.Position: Int] = [:]
        for (row, commit) in rows.enumerated() {
            rowOf[commit] = row
        }

        var widest = 0
        for (index, row) in drawn.enumerated() {
            let tops = row.lines.compactMap(\.top.column)
            let bottomsAbove = index == 0 ? [] : drawn[index - 1].lines.compactMap(\.bottom.column)
            #expect(tops.sorted() == Set(bottomsAbove).sorted(), "row \(index) from \(names)")
            if index > 0 {
                var colorAbove: [Int: Int] = [:]
                for line in drawn[index - 1].lines {
                    if let column = line.bottom.column { colorAbove[column] = line.color }
                }
                for line in row.lines {
                    if let column = line.top.column {
                        #expect(line.color == colorAbove[column], "row \(index) from \(names)")
                    }
                }
            }
            // The line into the dot can be the color of another branch, which
            // the commit's own starts from.
            for line in row.lines where line.top == .commit && line.bottom == .column(row.column) {
                #expect(line.color == row.color, "row \(index) from \(names)")
            }
            #expect(!row.lines.contains { $0.top == .column(row.column) && $0.bottom == .column(row.column) })
            #expect(row.lines.allSatisfy { $0.bottom != .commit || ($0.top.column ?? -1) >= row.column }, "row \(index) from \(names)")
            #expect(!row.lines.contains { $0.top == .cut(row.column) || $0.bottom == .cut(row.column) })
            let cutColumns = row.lines.flatMap { line in
                [line.top, line.bottom].compactMap { end in
                    if case .cut(let column) = end { column } else { nil }
                }
            }
            #expect(cutColumns.count == Set(cutColumns).count, "row \(index) from \(names)")
            let columns = [row.column] + row.lines.flatMap { [$0.top.anyColumn, $0.bottom.anyColumn].compactMap(\.self) }
            #expect(row.width == columns.max()! + 1)
            widest = max(widest, row.width)
        }
        #expect(drawn.last?.lines.allSatisfy { $0.bottom == .commit } ?? true)
        #expect(layout.width == widest)

        // Follows a line down from a column at a row's bottom edge, and
        // returns where it ends: the row of a dot, or of a cut.
        func follow(_ column: Int, below row: Int) throws -> (row: Int, isCut: Bool) {
            var column = column
            var next = row + 1
            while true {
                let continuing = try #require(drawn[next].lines.first { $0.top == .column(column) })
                switch continuing.bottom {
                case .column(let below): column = below
                case .commit: return (next, false)
                case .cut: return (next, true)
                }
                next += 1
            }
        }

        var cuts = 0
        var cutTo: Set<CommitGraph.Position> = []
        for (index, row) in drawn.enumerated() {
            var reached: [CommitGraph.Position] = []
            var cutRows: [Int] = []
            for line in row.lines where line.top == .commit {
                let end = try follow(try #require(line.bottom.column), below: index)
                if end.isCut { cutRows.append(end.row) } else { reached.append(rows[end.row]) }
            }
            let parents = try graph.parents(of: rows[index]).reduce(into: [CommitGraph.Position]()) { list, parent in
                if !list.contains(parent) { list.append(parent) }
            }
            let near = parents.filter { rowOf[$0]! - index <= LaneLayout.longestLine }
            let far = parents.filter { rowOf[$0]! - index > LaneLayout.longestLine }
            #expect(reached.count == Set(reached).count)
            #expect(Set(reached) == Set(near), "row \(index) from \(names)")
            #expect(cutRows == Array(repeating: index + LaneLayout.cutLength, count: far.count))
            cuts += far.count
            cutTo.formUnion(far)
        }

        // Every line that starts at an arrow reaches a commit two rows below,
        // which has a child far above.
        var startsFrom: Set<CommitGraph.Position> = []
        for (index, row) in drawn.enumerated() {
            for line in row.lines {
                guard case .cut(let column) = line.top else { continue }
                let end = try follow(column, below: index)
                #expect(!end.isCut)
                #expect(end.row == index + LaneLayout.cutLength)
                startsFrom.insert(rows[end.row])
            }
        }
        #expect(startsFrom.isSubset(of: cutTo))
        for parent in cutTo {
            #expect(drawn[rowOf[parent]!].lines.contains { $0.bottom == .commit }, "a line reaches \(parent)")
        }
        return cuts
    }

    /// Lays out commits by their numbers, with the default branch's newest and
    /// the names of other branches' newest by theirs.
    private func laidOut(_ numbers: [Int], in graph: CommitGraph, main: Int? = nil, names: [Int: String] = [:]) throws -> LaneLayout {
        func position(_ number: Int) throws -> CommitGraph.Position { try #require(graph.position(of: id(number))) }
        var branches = LaneLayout.Branches(main: try main.map { [try position($0)] } ?? [])
        for (number, name) in names { branches.names[try position(number)] = name }
        var layout = LaneLayout(graph: graph, branches: branches)
        try layout.append(try numbers.map { try #require(graph.position(of: id($0))) }, isComplete: true)
        return layout
    }

    private func branchAndMerge() throws -> (CommitGraph, CommitGraph.Position, CommitGraph.Position, CommitGraph.Position, CommitGraph.Position) {
        let graph = try CommitGraph(format: .sha1).adding([
            commit(1), commit(2, parents: [1]), commit(3, parents: [1]), commit(4, parents: [2, 3]),
        ])
        let positions = try [4, 2, 3, 1].map { try #require(graph.position(of: id($0))) }
        return (graph, positions[0], positions[1], positions[2], positions[3])
    }

    /// Commits in a line, each the parent of the next.
    private func chain(_ numbers: ClosedRange<Int>) -> [CommitGraph.NewerCommit] {
        numbers.map { commit($0, parents: $0 == numbers.lowerBound ? [] : [$0 - 1]) }
    }

    private func id(_ number: Int) -> ObjectID {
        ObjectID(hex: String(repeating: "0", count: 32) + String(format: "%08x", number))!
    }

    private func commit(_ number: Int, parents: [Int] = []) -> CommitGraph.NewerCommit {
        CommitGraph.NewerCommit(id: id(number), parents: parents.map(id), commitTime: Int64(number))
    }
}

extension LaneLayout.Line.End {
    /// The column at the row's edge, if the line ends there.
    var column: Int? {
        if case .column(let column) = self { column } else { nil }
    }

    /// The column, unless the line ends at the dot.
    var anyColumn: Int? {
        switch self {
        case .column(let column), .cut(let column): column
        case .commit: nil
        }
    }
}
