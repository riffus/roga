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
    /// `main` is the default branch's newest commit, if there is one.
    func layout(_ parents: [Int: [Int]], tips: [Int], main: Int? = nil) throws -> (LaneLayout, CommitGraph) {
        let newer = parents.keys.sorted().map { number in
            CommitGraph.NewerCommit(id: id(number), parents: parents[number]!.map(id), commitTime: Int64(number))
        }
        let graph = try CommitGraph(format: .sha1).adding(newer)
        var order = try HistoryOrder(graph: graph, tips: tips.map { graph.position(of: id($0))! }, sort: .date)
        var layout = LaneLayout(graph: graph, branches: LaneLayout.Branches(main: main.map { [graph.position(of: id($0))!] } ?? []))
        try layout.append(try order.next(Int.max), isComplete: true)
        return (layout, graph)
    }

    /// A line of commits from `count - 1`, the newest, down to 0.
    func chain(_ count: Int) -> [Int: [Int]] {
        Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, $0 == 0 ? [] : [$0 - 1]) })
    }

    /// The row of the layout a commit is in.
    func row(of commit: Int, in layout: LaneLayout, _ graph: CommitGraph) throws -> Int {
        let position = try #require(graph.position(of: id(commit)))
        return try #require(layout.row(of: position))
    }

    /// Which columns a row's lines use at its top edge.
    func columnsAtTop(_ row: LaneLayout.Row) -> [Int] {
        row.lines.compactMap { if case .column(let column) = $0.top { column } else { nil } }
    }

    /// Every row as history draws it, with the worktrees' rows among the
    /// commits'.
    func drawn(_ lines: WorkingTreeLines, over layout: LaneLayout, above places: [Int?]) -> [LaneLayout.Row] {
        let inserted = InsertedRows(above: places)
        return (0..<layout.count + places.count).map { row in
            if let index = inserted.index(ofRow: row) {
                var drawn = lines.rows[index]
                if let commit = places[index] { drawn.lines = WorkingTreeLines.crossing(above: layout.row(commit)) + drawn.lines }
                return drawn
            }
            let commit = inserted.commit(atRow: row)!
            return lines.adding(to: layout.row(commit), at: commit)
        }
    }

    @Test func aRowAtTheTopHasOnlyADot() throws {
        let line = WorkingTreeLines(layout: try layout([0: []], tips: [0]).0, above: [nil])
        #expect(line.rows[0] == LaneLayout.Row(column: 0, color: LaneLayout.color(ofColumn: 0), lines: []))
    }

    /// Over a branch's newest commit, the line looks like the branch going on.
    @Test func goesStraightIntoTheNewestCommitBelow() throws {
        let (layout, _) = try layout(chain(3), tips: [2])
        let line = WorkingTreeLines(layout: layout, above: [0])
        let column = layout.row(0).column
        let color = layout.row(0).color
        #expect(line.rows[0] == LaneLayout.Row(column: column, color: color, lines: [Line(top: .commit, bottom: .column(column), color: color, isDashed: true)]))
        #expect(line.adding(to: layout.row(0), at: 0).lines.last == Line(top: .column(column), bottom: .commit, color: color, isDashed: true))
        #expect(line.adding(to: layout.row(1), at: 1) == layout.row(1))
        #expect(WorkingTreeLines.crossing(above: layout.row(0)).isEmpty)
    }

    /// Over a commit whose line comes down from a newer one, the worktree's
    /// line takes another column and curves into the dot, and the commit's
    /// line goes on through the worktree's row.
    @Test func curvesIntoACommitWithALineFromAbove() throws {
        // A branch with three newer commits, and a worktree where it left the
        // line.
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [1], 4: [3], 5: [4]]
        let (layout, graph) = try layout(parents, tips: [2, 5], main: 2)
        let commit = try row(of: 1, in: layout, graph)
        let line = WorkingTreeLines(layout: layout, above: [commit])
        let below = layout.row(commit)
        let crossing = WorkingTreeLines.crossing(above: below)
        #expect(Set(crossing.map(\.top)) == Set(columnsAtTop(below).map(LaneLayout.Line.End.column)))
        #expect(crossing.allSatisfy { $0.top == $0.bottom })
        let column = line.rows[0].column
        #expect(!columnsAtTop(below).contains(column))
        // The commit's own color, though the line is in another column.
        #expect(line.rows[0].color == below.color)
        #expect(line.adding(to: below, at: commit).lines.last == Line(top: .column(column), bottom: .commit, color: below.color, isDashed: true))
        checkLines(line, over: layout, above: [commit])
    }

    /// The lines that cross a worktree's row are drawn as they are in the
    /// commit's row below, faded or dashed, and only the ones that come in
    /// from above.
    @Test func crossingLinesKeepHowTheyreDrawn() {
        let row = LaneLayout.Row(column: 0, lines: [
            Line(top: .column(1), bottom: .column(1), color: 3, isFaded: true),
            Line(top: .column(0), bottom: .commit, color: 2, isDashed: true),
            Line(top: .commit, bottom: .column(0), color: 2),
            Line(top: .cut(2), bottom: .column(2), color: 4),
            Line(top: .column(3), bottom: .column(2), color: 5),
        ])
        #expect(WorkingTreeLines.crossing(above: row) == [
            Line(top: .column(1), bottom: .column(1), color: 3, isFaded: true),
            Line(top: .column(0), bottom: .column(0), color: 2, isDashed: true),
            Line(top: .column(3), bottom: .column(3), color: 5),
        ])
    }

    @Test func worktreesOnOneCommitHaveALineEach() throws {
        let (layout, _) = try layout(chain(5), tips: [4])
        let places: [Int?] = [0, 0, 0]
        let lines = WorkingTreeLines(layout: layout, above: places)
        checkLines(lines, over: layout, above: places)
        #expect(lines.rows.map(\.column) == [0, 1, 2])
        // The ones above go on through the rows below them.
        #expect(columnsAtTop(lines.rows[2]) == [0, 1])
        #expect(lines.adding(to: layout.row(0), at: 0).lines.filter { $0.bottom == .commit }.count == 3)
    }

    /// The commits' own lines stay as they are.
    @Test func dashesEveryWorktreesLine() throws {
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [0], 4: [3], 5: [0], 6: [5]]
        let (layout, graph) = try layout(parents, tips: [2, 4, 6])
        let places = try [2, 4, 6].map { try row(of: $0, in: layout, graph) }.sorted()
        let lines = WorkingTreeLines(layout: layout, above: [nil] + places)
        #expect(lines.rows.allSatisfy { $0.lines.allSatisfy { $0.isDashed } })
        for row in 0..<layout.count {
            let own = layout.row(row).lines
            let drawn = lines.adding(to: layout.row(row), at: row).lines
            #expect(Array(drawn.prefix(own.count)) == own)
            #expect(own.allSatisfy { !$0.isDashed })
            #expect(drawn.dropFirst(own.count).allSatisfy { $0.isDashed })
        }
    }

    @Test func eachBranchsLineRunsIntoItsOwnColumn() throws {
        // Three branches off one commit, each with a worktree on its newest.
        let parents: [Int: [Int]] = [0: [], 1: [0], 2: [1], 3: [0], 4: [3], 5: [0], 6: [5]]
        let (layout, graph) = try layout(parents, tips: [2, 4, 6])
        let places = try [2, 4, 6].map { try row(of: $0, in: layout, graph) }.sorted()
        let lines = WorkingTreeLines(layout: layout, above: places)
        checkLines(lines, over: layout, above: places)
        for (worktree, commit) in places.enumerated() {
            #expect(lines.rows[worktree].column == layout.row(commit).column)
        }
    }

    @Test func worktreesInAnEmptyRepositoryHaveOnlyDots() {
        let layout = LaneLayout(graph: CommitGraph(format: .sha1))
        let lines = WorkingTreeLines(layout: layout, above: [nil, nil])
        #expect(lines.rows.map(\.column) == [0, 0])
        #expect(lines.rows.map(\.lines) == [[], []])
    }

    /// Checks that nothing in the graph touches anything it shouldn't: every
    /// line goes on from one row to the next, no two lines share a column at
    /// an edge, no line runs through a dot, and every worktree's line runs from
    /// its dot into the commit below.
    func checkLines(_ lines: WorkingTreeLines, over layout: LaneLayout, above places: [Int?], sourceLocation: SourceLocation = #_sourceLocation) {
        let rows = drawn(lines, over: layout, above: places)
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
            let through = row.lines.compactMap { line -> Int? in
                if case .column(let from) = line.top, case .column(let to) = line.bottom, from == to { from } else { nil }
            }
            #expect(!through.contains(row.column), "a line runs through the dot of row \(index)", sourceLocation: sourceLocation)
        }
        for (worktree, place) in places.enumerated() {
            let starts = lines.rows[worktree].lines.filter { $0.top == .commit }.count
            #expect(starts == (place == nil ? 0 : 1), sourceLocation: sourceLocation)
            guard let place else { continue }
            let own = layout.row(place).lines.filter { $0.bottom == .commit }.count
            let sharing = places.filter { $0 == place }.count
            #expect(lines.adding(to: layout.row(place), at: place).lines.filter { $0.bottom == .commit }.count == own + sharing, sourceLocation: sourceLocation)
        }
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
        var places = try (0..<Int(random.next() % 8 + 1)).map { _ -> Int? in
            random.next() % 12 == 0 ? nil : try row(of: Int(random.next() % UInt64(count)), in: layout, graph)
        }
        places.sort { ($0 ?? -1) < ($1 ?? -1) }
        let lines = WorkingTreeLines(layout: layout, above: places)
        checkLines(lines, over: layout, above: places)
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
