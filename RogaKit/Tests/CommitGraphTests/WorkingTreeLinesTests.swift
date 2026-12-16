import Foundation
import GitCore
import Testing
@testable import CommitGraph

struct WorkingTreeLinesTests {
    typealias Line = LaneLayout.Line

    /// A commit's ID from a number.
    func id(_ number: Int) -> ObjectID {
        ObjectID(hex: String(format: "%040x", number + 1))!
    }

    /// A graph from each commit's parents, and a layout of it with the tips in
    /// the order given, which puts the newest first because of the dates.
    func layout(_ parents: [Int: [Int]], tips: [Int], rowsLaidOut: Int? = nil) throws -> (LaneLayout, CommitGraph) {
        let newer = parents.keys.sorted().map { number in
            CommitGraph.NewerCommit(id: id(number), parents: parents[number]!.map(id), commitTime: Int64(number))
        }
        let graph = try CommitGraph(format: .sha1).adding(newer)
        var order = try HistoryOrder(graph: graph, tips: tips.map { graph.position(of: id($0))! }, sort: .date)
        var layout = LaneLayout(graph: graph)
        if let rowsLaidOut {
            try layout.append(try order.next(rowsLaidOut + LaneLayout.longestLine), isComplete: false)
        } else {
            try layout.append(try order.next(Int.max), isComplete: true)
        }
        return (layout, graph)
    }

    /// A line of commits from `count - 1`, the newest, down to 0.
    func chain(_ count: Int) -> [Int: [Int]] {
        Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, $0 == 0 ? [] : [$0 - 1]) })
    }

    /// Which columns a row's lines use at its top edge.
    func columnsAtTop(_ row: LaneLayout.Row) -> [Int] {
        row.lines.compactMap { if case .column(let column) = $0.top { column } else { nil } }
    }

    @Test func hasNoLineWithoutAHead() throws {
        let line = WorkingTreeLines(layout: try layout([0: []], tips: [0]).0, heads: [nil])
        #expect(line.topRows[0] == LaneLayout.Row(column: 0, lines: []))
    }

    @Test func goesStraightIntoHeadInTheFirstRow() throws {
        let (layout, graph) = try layout(chain(3), tips: [2])
        let line = WorkingTreeLines(layout: layout, heads: [graph.position(of: id(2))])
        let column = layout.row(0).column
        let color = column % LaneLayout.colors
        #expect(line.topRows[0] == LaneLayout.Row(column: column, color: color, lines: [Line(top: .commit, bottom: .column(column), color: color)]))
        #expect(line.adding(to: layout.row(0), at: 0).lines.last == Line(top: .column(column), bottom: .commit, color: color))
        #expect(line.adding(to: layout.row(1), at: 1) == layout.row(1))
    }

    @Test func runsPastCommitsAboveHeadInAFreeColumn() throws {
        // A branch with three newer commits, and HEAD where it left the line.
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [1], 4: [3], 5: [4]]
        let (layout, graph) = try layout(parents, tips: [2, 5])
        let head = try #require(graph.position(of: id(2)))
        let headRow = try #require(layout.rows.firstIndex(of: head))
        #expect(headRow > 0)
        let line = WorkingTreeLines(layout: layout, heads: [head])

        let column = (0..<headRow).map { layout.row($0).width }.max()!
        let color = column % LaneLayout.colors
        #expect(line.topRows[0].column == column)
        #expect(line.topRows[0].color == color)
        #expect(line.topRows[0].lines == [Line(top: .commit, bottom: .column(column), color: color)])
        for row in 0..<headRow {
            #expect(!columnsAtTop(layout.row(row)).contains(column))
            #expect(line.adding(to: layout.row(row), at: row).lines.last == Line(top: .column(column), bottom: .column(column), color: color))
        }
        let drawn = line.adding(to: layout.row(headRow), at: headRow)
        #expect(!columnsAtTop(layout.row(headRow)).contains(column))
        #expect(drawn.lines.last == Line(top: .column(column), bottom: .commit, color: color))
        #expect(line.adding(to: layout.row(headRow + 1), at: headRow + 1) == layout.row(headRow + 1))
    }

    @Test func widensTheRowsItCrosses() throws {
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [0]]
        let (layout, graph) = try layout(parents, tips: [1, 2])
        let line = WorkingTreeLines(layout: layout, heads: [graph.position(of: id(1))])
        #expect(line.adding(to: layout.row(0), at: 0).width == line.topRows[0].column + 1)
    }

    @Test func cutsALineThatsTooLong() throws {
        let length = LaneLayout.longestLine + 20
        let (layout, graph) = try layout(chain(length + 5), tips: [length + 4])
        let head = try #require(graph.position(of: id(4)))
        let headRow = try #require(layout.rows.firstIndex(of: head))
        #expect(headRow > LaneLayout.longestLine)
        let line = WorkingTreeLines(layout: layout, heads: [head])

        let column = line.topRows[0].column
        let color = column % LaneLayout.colors
        #expect(line.topRows[0].lines == [Line(top: .commit, bottom: .column(column), color: color)])
        #expect(line.adding(to: layout.row(0), at: 0).lines.last == Line(top: .column(column), bottom: .column(column), color: color))
        #expect(line.adding(to: layout.row(1), at: 1).lines.last == Line(top: .column(column), bottom: .cut(column), color: color))
        #expect(line.adding(to: layout.row(2), at: 2) == layout.row(2))
        #expect(line.adding(to: layout.row(headRow - 3), at: headRow - 3) == layout.row(headRow - 3))
        // The end of the line keeps the color it started with.
        let end = layout.row(headRow - 1).width
        #expect(line.adding(to: layout.row(headRow - 2), at: headRow - 2).lines.last == Line(top: .cut(end), bottom: .column(end), color: color))
        #expect(line.adding(to: layout.row(headRow - 1), at: headRow - 1).lines.last == Line(top: .column(end), bottom: .column(end), color: color))
        #expect(line.adding(to: layout.row(headRow), at: headRow).lines.last == Line(top: .column(end), bottom: .commit, color: color))
    }

    @Test func pointsDownWhenHeadIsntLaidOutYet() throws {
        let (layout, graph) = try layout(chain(400), tips: [399], rowsLaidOut: 10)
        let head = try #require(graph.position(of: id(0)))
        #expect(!layout.rows.contains(head))
        let line = WorkingTreeLines(layout: layout, heads: [head])
        let column = line.topRows[0].column
        #expect(line.adding(to: layout.row(1), at: 1).lines.last == Line(top: .column(column), bottom: .cut(column), color: column % LaneLayout.colors))
    }

    /// Checks that nothing in the graph touches anything it shouldn't: every
    /// line is whole from a worktree's dot to its commit's, or cut at both
    /// ends, and no two lines or dots share a column.
    func checkLines(_ lines: WorkingTreeLines, over layout: LaneLayout, heads: [LaneLayout.Position?], sourceLocation: SourceLocation = #_sourceLocation) {
        let top = lines.topRows.count
        let rows = lines.topRows + (0..<layout.count).map { lines.adding(to: layout.row($0), at: $0) }
        for index in rows.indices {
            let row = rows[index]
            let above = columnsAtTop(row)
            let below = row.lines.compactMap { if case .column(let column) = $0.bottom { column } else { nil } }
            #expect(Set(above).count == above.count, "two lines share a column at the top of row \(index)", sourceLocation: sourceLocation)
            #expect(Set(below).count == below.count, "two lines share a column at the bottom of row \(index)", sourceLocation: sourceLocation)
            if index > 0 {
                let before = rows[index - 1].lines.compactMap { if case .column(let column) = $0.bottom { column } else { nil } }
                #expect(Set(before) == Set(above), "a line breaks off over row \(index)", sourceLocation: sourceLocation)
            }
            // No line runs through the row's dot.
            let through = row.lines.compactMap { line -> Int? in
                if case .column(let from) = line.top, case .column(let to) = line.bottom, from == to { from } else { nil }
            }
            if index < heads.count || index >= top {
                #expect(!through.contains(row.column), "a line runs through the dot of row \(index)", sourceLocation: sourceLocation)
            }
        }
        for (worktree, head) in heads.enumerated() {
            guard let head else {
                #expect(!lines.topRows[worktree].lines.contains { $0.top == .commit }, sourceLocation: sourceLocation)
                continue
            }
            #expect(lines.topRows[worktree].lines.filter { $0.top == .commit }.count == 1, sourceLocation: sourceLocation)
            guard let headRow = layout.row(of: head) else { continue }
            let own = layout.row(headRow).lines.filter { $0.bottom == .commit }.count
            let sharing = heads.filter { $0 == head }.count
            #expect(lines.adding(to: layout.row(headRow), at: headRow).lines.filter { $0.bottom == .commit }.count == own + sharing, sourceLocation: sourceLocation)
        }
    }

    @Test func eachBranchsLineRunsIntoItsOwnColumn() throws {
        // Three branches off one commit, whose newest commits are each in a
        // column that nothing uses above them.
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [0], 4: [3], 5: [0], 6: [5]]
        let (layout, graph) = try layout(parents, tips: [2, 4, 6])
        // In another order than history's.
        let heads = [4, 2, 6].map { graph.position(of: id($0)) }
        let lines = WorkingTreeLines(layout: layout, heads: heads)
        checkLines(lines, over: layout, heads: heads)
        for (worktree, head) in heads.enumerated() {
            let headRow = try #require(layout.row(of: head!))
            #expect(lines.topRows[worktree].column == layout.row(headRow).column)
        }
    }

    /// The first and the third worktree have changes, and the second doesn't.
    @Test func dashesTheLinesOfSomeWorktrees() throws {
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [0], 4: [3], 5: [0], 6: [5]]
        let (layout, graph) = try layout(parents, tips: [2, 4, 6])
        let heads = [4, 2, 6].map { graph.position(of: id($0)) }
        let plain = WorkingTreeLines(layout: layout, heads: heads)
        let dashed = WorkingTreeLines(layout: layout, heads: heads, dashed: [0, 2])
        for (worktree, head) in heads.enumerated() {
            let isDashed = worktree != 1
            let column = dashed.topRows[worktree].column
            #expect(dashed.topRows[worktree].lines.filter { $0.top == .commit }.map(\.isDashed) == [isDashed])
            let headRow = try #require(layout.row(of: head!))
            for row in 0...headRow {
                let added = dashed.adding(to: layout.row(row), at: row).lines.dropFirst(layout.row(row).lines.count)
                #expect(added.filter { $0.top == .column(column) }.map(\.isDashed) == [isDashed])
            }
        }
        // The lines are where they'd be anyway.
        func undashed(_ row: LaneLayout.Row) -> LaneLayout.Row {
            var row = row
            for index in row.lines.indices { row.lines[index].isDashed = false }
            return row
        }
        #expect(dashed.topRows.map(undashed) == plain.topRows)
        #expect((0..<layout.count).allSatisfy { undashed(dashed.adding(to: layout.row($0), at: $0)) == plain.adding(to: layout.row($0), at: $0) })
    }

    @Test func worktreesOnOneCommitHaveALineEach() throws {
        let (layout, graph) = try layout(chain(5), tips: [4])
        let heads = Array(repeating: graph.position(of: id(4)), count: 3)
        let lines = WorkingTreeLines(layout: layout, heads: heads)
        checkLines(lines, over: layout, heads: heads)
        #expect(lines.topRows.map(\.column) == [0, 1, 2])
    }

    @Test func aWorktreesLineStaysWhenAnotherComesAndGoes() throws {
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [0], 4: [3], 5: [0], 6: [5]]
        let (layout, graph) = try layout(parents, tips: [2, 4, 6])
        let heads = [2, 4, 6].map { graph.position(of: id($0)) }
        let all = WorkingTreeLines(layout: layout, heads: heads)
        let two = WorkingTreeLines(layout: layout, heads: [heads[0], heads[2]])
        #expect(two.topRows[0].column == all.topRows[0].column)
        #expect(two.topRows[1].column == all.topRows[2].column)
    }

    @Test func linesCrossTheRowsWithoutAWorktree() throws {
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [0]]
        let (layout, graph) = try layout(parents, tips: [1, 2])
        let heads = [1, 2].map { graph.position(of: id($0)) }
        let lines = WorkingTreeLines(layout: layout, heads: heads, plainRows: 1)
        checkLines(lines, over: layout, heads: heads)
        #expect(lines.topRows.count == 3)
        #expect(Set(columnsAtTop(lines.topRows[2])) == Set(lines.topRows.prefix(2).map(\.column)))
        #expect(!lines.topRows[2].lines.contains { $0.top == .commit || $0.bottom == .commit })
    }

    @Test func worktreesFarDownAreCutWithoutTouchingTheOthers() throws {
        let length = LaneLayout.longestLine + 60
        let (layout, graph) = try layout(chain(length), tips: [length - 1])
        let heads = [0, length - 1, 5, 6, length - 3, 5].map { graph.position(of: id($0)) } + [nil]
        let lines = WorkingTreeLines(layout: layout, heads: heads)
        checkLines(lines, over: layout, heads: heads)
        // Both ends of a cut line have its color.
        let end = try #require(layout.row(of: heads[0]!))
        #expect(lines.adding(to: layout.row(end), at: end).lines.last?.color == lines.topRows[0].color)
    }

    @Test func worktreesInAnEmptyRepositoryHaveOnlyDots() {
        let layout = LaneLayout(graph: CommitGraph(format: .sha1))
        let lines = WorkingTreeLines(layout: layout, heads: [nil, nil])
        #expect(lines.topRows.map(\.column) == [0, 0])
        #expect(lines.topRows.map(\.lines) == [[], []])
    }

    @Test(arguments: 0..<60) func linesNeverTouchInAnyHistory(seed: Int) throws {
        var random = SplitMix(state: UInt64(seed) &* 7_919 &+ 1)
        let count = [12, 40, 160, 320][seed % 4]
        var parents: [Int: [Int]] = [0: []]
        for commit in 1..<count {
            // Mostly the commit before, sometimes one further back, and some merges.
            func earlier() -> Int { max(0, commit - 1 - Int(random.next() % UInt64(min(commit, 12)))) }
            var own = [random.next() % 3 == 0 ? earlier() : commit - 1]
            if random.next() % 6 == 0 { let other = earlier(); if other != own[0] { own.append(other) } }
            parents[commit] = own
        }
        let withChildren = Set(parents.values.joined())
        let tips = (0..<count).filter { !withChildren.contains($0) }
        let (layout, graph) = try layout(parents, tips: tips)
        let heads = (0..<Int(random.next() % 8 + 1)).map { _ -> LaneLayout.Position? in
            random.next() % 12 == 0 ? nil : graph.position(of: id(Int(random.next() % UInt64(count))))
        }
        let lines = WorkingTreeLines(layout: layout, heads: heads, plainRows: Int(random.next() % 2))
        checkLines(lines, over: layout, heads: heads)
    }

    /// A small generator that gives the same numbers for a seed every time.
    struct SplitMix {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }
}
