import AgentHooks
import AppKit
import CommitGraph
import Foundation
import GitCore
import GitRunner
import RepositoryEngine
import TestSupport
import Testing
@testable import HistoryUI
@testable import RogaUI

/// History's rows for the worktrees that have something going on, each right
/// above the commit it's on (decisions 176 and 202).
@Suite(.timeLimit(.minutes(1)))
struct LiveRowsTests {
    static func worktree(_ path: String, files: Int = 0, agent: AgentPhase? = nil, hasConflicts: Bool = false, branch: String? = nil) -> LiveWorktree {
        let worktree = Worktree(path: path, branch: branch.map { Ref.branchPrefix + $0 })
        let line = agent.flatMap { phase in
            AgentLine([WorktreeAgent(id: SessionKey(host: .claude, id: path), host: .claude, phase: phase, since: .now, activity: "Run the tests")])
        }
        return LiveWorktree(facts: WorktreeFacts(worktree: worktree, uncommittedFiles: files, hasConflicts: hasConflicts, agent: line?.summary), agent: line)
    }

    // MARK: Which rows there are

    @Test func aWorktreeHasARowWhileSomethingGoesOnThere() {
        #expect(!Self.worktree("a").isLive)
        #expect(Self.worktree("a", files: 1).isLive)
        #expect(Self.worktree("a", agent: .working).isLive)
        #expect(!Self.worktree("a", agent: .idle).isLive)
    }

    /// An agent that finished and left nothing uncommitted has nothing in
    /// history for anyone to look at (decision 188).
    @Test func aFinishedAgentShowsOnlyWithChanges() {
        let clean = Self.worktree("a", agent: .finished(failed: false))
        #expect(!clean.isLive)
        #expect(clean.historyWords == nil)
        // The refs card lists every worktree, and still says so there.
        #expect(clean.cardWords != nil)
        let changed = Self.worktree("a", files: 1, agent: .finished(failed: false))
        #expect(changed.isLive)
        #expect(changed.historyWords != nil)
        // Git can't say that there's nothing there.
        var unknown = clean
        unknown.facts.statusFailure = "fatal: index file corrupt"
        #expect(unknown.historyWords != nil)
        // One that needs someone shows with or without changes.
        for phase in [AgentPhase.working, .waiting(.permission), .waiting(.question), .finished(failed: true)] {
            #expect(Self.worktree("a", agent: phase).isLive)
            #expect(Self.worktree("a", agent: phase).historyWords != nil)
        }
    }

    /// One session that failed or still works keeps the row for the rest.
    @Test func aFinishedAgentShowsBesideOneThatNeedsSomeone() {
        func worktree(_ phases: [AgentPhase]) -> LiveWorktree {
            var worktree = Self.worktree("a")
            worktree.agent = AgentLine(phases.enumerated().map { index, phase in
                WorktreeAgent(id: SessionKey(host: .claude, id: "\(index)"), host: .claude, phase: phase, since: .now)
            })
            return worktree
        }
        #expect(!worktree([.finished(failed: false), .finished(failed: false)]).isLive)
        #expect(worktree([.finished(failed: false), .finished(failed: true)]).isLive)
        #expect(worktree([.finished(failed: false), .working]).isLive)
    }

    // MARK: What a row says

    @Test func anAgentsWordsFollowItsMark() throws {
        let working = try #require(LiveRowWords(Self.worktree("a", files: 3, agent: .working)))
        #expect(working.mark == .agent(.working))
        #expect(working.words == "Run the tests")
        let waiting = try #require(LiveRowWords(Self.worktree("a", agent: .waiting(.permission))))
        #expect(waiting.words == "Approval required: Run the tests")
        #expect(LiveRowWords(Self.worktree("a", files: 3)) == nil)
    }

    /// A blue dot means that nobody has looked, so it goes once someone has,
    /// while what the agent said stays for a moment.
    @Test func aFinishedAgentsDotGoesOnceItsSeen() throws {
        var worktree = Self.worktree("a", agent: .finished(failed: false))
        #expect(try #require(LiveRowWords(worktree)).mark == .agent(.finished))
        worktree.facts.agent = nil
        #expect(try #require(LiveRowWords(worktree)).mark == nil)
        #expect(try #require(LiveRowWords(Self.worktree("a", agent: .finished(failed: true)))).mark == .failed)
    }

    /// The refs card has room for one thing, so conflicts show over an agent
    /// at work, and an agent that waits shows over them. A row in history has
    /// room for both, unless it's a jj change's, which has its own mark.
    @Test func conflictsShowUnlessAnAgentWaits() {
        let working = Self.worktree("a", files: 1, agent: .working, hasConflicts: true)
        let waiting = Self.worktree("a", files: 1, agent: .waiting(.question), hasConflicts: true)
        #expect(working.cardWords == nil)
        #expect(waiting.cardWords != nil)
        #expect(working.historyWords != nil)
        var workspace = working
        workspace.facts.worktree.jjWorkspace = "default"
        #expect(workspace.historyWords == nil)
        workspace.agent = waiting.agent
        #expect(workspace.historyWords != nil)
    }

    // MARK: In history

    /// A repository with a linked worktree for each of these branches, the
    /// first commit's model, and its worktrees as git lists them.
    private func makeModel(branches: [String], detached: Bool = false) async throws -> (model: RepositoryModel, worktrees: [LiveWorktree]) {
        let folder = try makeTemporaryFolder()
        let repository = folder + "/basic"
        let git = try await TestGit.make()
        _ = try await git.run(GitCommand("clone", "--quiet", "--no-local", try await Fixture.repository("basic"), repository))
        for branch in branches {
            _ = try await git.run(GitCommand("worktree", "add", "--quiet", "-b", branch, folder + "/" + branch, "HEAD~1", in: repository))
        }
        if detached {
            _ = try await git.run(GitCommand("worktree", "add", "--quiet", "--detach", folder + "/detached", "HEAD", in: repository))
        }
        let session = try await RepositorySession.open(containing: repository, git: git)
        let worktrees = try await session.worktrees()
        let model = RepositoryModel(session: session, worktree: worktrees[0].path, keepsCommitGraphCurrent: { false })
        await model.load()
        return (model, worktrees.map { LiveWorktree(facts: WorktreeFacts(worktree: $0)) })
    }

    /// The row of a worktree, which is right above the commit it's on.
    private func row(of worktree: LiveWorktree, in model: RepositoryModel, sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        let row = try #require(model.worktreeRows.row(of: worktree.path), sourceLocation: sourceLocation)
        var below = row + 1
        while model.worktreeRows.folder(atRow: below) != nil { below += 1 }
        let head = model.history?.refs.detachedHeads[worktree.path] ?? worktree.facts.worktree.head
        #expect(model.commit(atRow: below) == head, sourceLocation: sourceLocation)
        return row
    }

    @Test func eachWorktreeWithFilesHasARowInGitsOrder() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two"])
        let commits = model.rowCount
        let top = try #require(model.commit(atRow: 0))
        model.show(liveWorktrees: worktrees)
        #expect(model.rowCount == commits)

        worktrees[2].facts.uncommittedFiles = 2
        worktrees[2].stagedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.folders == [worktrees[2].path])
        let two = model.rowContent(try row(of: worktrees[2], in: model))
        #expect(two.subject == "2 changed files")
        // Its line runs to the commit with the branch's badge, and only
        // VoiceOver and the tooltip name it here.
        #expect(two.badges.isEmpty)
        #expect(two.spokenText == "two, 2 changed files")
        #expect(two.help?.hasPrefix("two") == true)
        #expect(two.dot == .hollow)
        #expect(model.workingTreeRow == nil)

        worktrees[1].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.folders == [worktrees[1].path, worktrees[2].path])
        // Each has a line of its own, into the same commit.
        let one = try row(of: worktrees[1], in: model)
        #expect(try row(of: worktrees[2], in: model) == one + 1)
        let columns = [model.rowContent(one), model.rowContent(one + 1)].compactMap(\.lanes?.column)
        #expect(Set(columns).count == 2)
        #expect(model.otherWorktree(atRow: one) == worktrees[1].path)
        #expect(model.otherWorktree(atRow: one + 2) == nil)
        // The commits above them stay where they were, and the ones below
        // move down for them.
        #expect(one > 0)
        #expect(model.commit(atRow: 0) == top)
        #expect(model.rowCount == commits + 2)
    }

    /// The lines that run past a worktree's commit to the commits below go on
    /// through its row, and its own line takes another column.
    @Test func theCommitsLinesCrossARowOnTheirWay() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        let row = try row(of: worktrees[1], in: model)
        let below = try #require(model.rowContent(row + 1).lanes)
        let lanes = try #require(model.rowContent(row).lanes)
        // The commit's row has the worktree's line coming into its dot, and
        // main's from its newest commit.
        let intoCommit = Set(below.lines.compactMap { line -> Int? in if case .column(let column) = line.top { column } else { nil } })
        #expect(intoCommit.contains(lanes.column))
        let crossing = intoCommit.subtracting([lanes.column])
        #expect(!crossing.isEmpty)
        for column in crossing {
            #expect(lanes.lines.contains { $0.top == .column(column) && $0.bottom == .column(column) })
        }
        #expect(lanes.lines.contains { $0.top == .commit && $0.bottom == .column(lanes.column) && $0.isDashed })
    }

    /// No row stands for the others, however many worktrees have something
    /// going on.
    @Test func everyWorktreeHasARow() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two", "three", "four", "five", "six", "seven"])
        for index in worktrees.indices where index > 0 { worktrees[index].facts.uncommittedFiles = 1 }
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.folders == worktrees.dropFirst().map(\.path))
        let first = try row(of: worktrees[1], in: model)
        for (offset, worktree) in worktrees.dropFirst().enumerated() {
            #expect(try row(of: worktree, in: model) == first + offset)
        }
    }

    /// This worktree's row says the same as the others'. Its dot has no ring,
    /// since `HEAD` is on the commit its line runs to, and it's the only row
    /// whose changes the panels show.
    @Test func thisWorktreesRowIsAmongThem() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 3, staged: 2)
        #expect(model.worktreeRows.folders == worktrees.map(\.path))
        // Below feature's newest commit, which is newer than main's.
        let row = try row(of: worktrees[0], in: model)
        #expect(row == 1)
        #expect(model.workingTreeRow == row)
        let own = model.rowContent(row)
        #expect(own.subject == "3 changed files")
        #expect(own.badges.isEmpty)
        #expect(!own.isCurrent)
        #expect(model.rowContent(row + 1).isCurrent)
        #expect(model.rowContent(try self.row(of: worktrees[1], in: model)).badges.isEmpty)
        #expect(model.otherWorktree(atRow: row) == nil)
    }

    @Test func aRepositoryWithOneWorktreeDoesntNameIt() async throws {
        let (model, worktrees) = try await makeModel(branches: [])
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 1)
        #expect(model.rowContent(try #require(model.workingTreeRow)).spokenText == "1 changed file")
    }

    /// How many files are uncommitted comes before what an agent says, so an
    /// agent that starts or stops moves nothing (decision 181).
    @Test func anAgentsWordsFollowTheFiles() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.uncommittedFiles = 2
        model.show(liveWorktrees: worktrees)
        let one = try row(of: worktrees[1], in: model)
        #expect(model.agentWords(atRow: one) == nil)
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        let version = model.historyVersion
        model.show(liveWorktrees: worktrees)
        #expect(model.historyVersion != version)
        let row = model.rowContent(one)
        #expect(row.subject == "2 changed files")
        #expect(model.agentWords(atRow: one)?.words == "Run the tests")
        #expect(row.spokenText.hasPrefix("one, 2 changed files, Claude Code is working"))

        worktrees[1].facts.hasConflicts = true
        worktrees[1].facts.unfinished = UnfinishedWork(work: .merge, conflicts: 1)
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(one).subject == "Merging · 1 file conflicts")
        #expect(model.rowContent(one).isWarning)
        #expect(model.agentWords(atRow: one) != nil)
    }

    @Test func anAgentGivesAWorktreeWithNoChangesARow() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"], detached: true)
        let line = Self.worktree("a", agent: .working).agent
        let detached = try #require(worktrees.firstIndex { $0.facts.worktree.branch == nil })
        worktrees[detached].agent = line
        worktrees[detached].facts.agent = line?.summary
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.folders == [worktrees[detached].path])
        let place = try self.row(of: worktrees[detached], in: model)
        let row = model.rowContent(place)
        #expect(row.dot == .small)
        // It's no commit either, so its line is dashed (decision 190).
        #expect(row.lanes?.lines.filter { $0.top == .commit }.map(\.isDashed) == [true])
        #expect(row.badges.isEmpty)
        // The smaller dot says that nothing's uncommitted, so the row starts
        // with what the agent does (decision 188).
        #expect(row.subject == nil)
        #expect(model.agentLeads(in: worktrees[detached]))
        #expect(row.spokenText.hasPrefix("\(worktrees[detached].facts.worktree.title), Claude Code is working"))
        #expect(row.spokenName == worktrees[detached].facts.worktree.title)
        #expect(model.agentWords(atRow: place)?.words == "Run the tests")
        #expect(row.body?.hasPrefix("Claude Code is working") == true)

        // The row goes once the agent finishes, and stays if it left files.
        let finished = Self.worktree("a", agent: .finished(failed: false)).agent
        worktrees[detached].agent = finished
        worktrees[detached].facts.agent = finished?.summary
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.count == 0)
        worktrees[detached].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.worktreeRows.folders == [worktrees[detached].path])
        #expect(model.rowContent(place).subject == "1 changed file")
        #expect(!model.agentLeads(in: worktrees[detached]))
        #expect(model.agentWords(atRow: place)?.words == "Run the tests")
    }

    /// What's underway still comes before the agent, with no files to count.
    @Test func aMergeWithNoChangesComesBeforeTheAgent() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        worktrees[1].facts.unfinished = UnfinishedWork(work: .merge, conflicts: 0)
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(try row(of: worktrees[1], in: model)).subject == "Merging")
        #expect(!model.agentLeads(in: worktrees[1]))
    }

    /// A clean jj workspace's row starts with its badge, then has the agent.
    @Test func aCleanWorkspacesAgentFollowsItsBadge() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.worktree.jjWorkspace = "one"
        model.show(liveWorktrees: worktrees)
        let one = try row(of: worktrees[1], in: model)
        #expect(model.rowContent(one).subject == "No changes")
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(one).subject == nil)
        #expect(model.rowContent(one).badges.map(\.title) == ["one@"])
        worktrees[1].agent = Self.worktree("a", agent: .finished(failed: false)).agent
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(one).subject == "No changes")
        #expect(model.agentWords(atRow: one) == nil)
    }

    /// The commit someone reads stays selected as rows come and go above it,
    /// and stays where it is as they come and go below it.
    @Test func theSelectionStaysOnItsCommit() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two"])
        model.show(liveWorktrees: worktrees)
        model.selectRow(2)
        let commit = try #require(model.commit(atRow: 2))
        worktrees[1].facts.uncommittedFiles = 1
        worktrees[2].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(try row(of: worktrees[2], in: model) < 4)
        #expect(model.selectedRows == [4])
        #expect(model.commit(atRow: 4) == commit)
        worktrees[1].facts.uncommittedFiles = 0
        model.show(liveWorktrees: worktrees)
        #expect(model.selectedRows == [3])
        #expect(model.commit(atRow: 3) == commit)

        model.selectRow(0)
        let first = try #require(model.commit(atRow: 0))
        worktrees[1].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.selectedRows == [0])
        #expect(model.selectedCommit.id == first)
    }

    /// Another worktree's row above this one's moves the selection with it.
    @Test func theSelectionStaysOnThisWorktreesRow() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        // As the window has it while it shows the linked worktree.
        model = RepositoryModel(session: model.session, worktree: worktrees[1].path, keepsCommitGraphCurrent: { false })
        await model.load()
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 1)
        model.selectWorkingTreeRow()
        let own = try row(of: worktrees[1], in: model)
        #expect(model.selectedRows == [own])
        worktrees[0].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(try row(of: worktrees[0], in: model) < own)
        #expect(model.workingTreeRow == own + 1)
        #expect(model.selectedRows == [own + 1])
        #expect(model.selectedChanges.isSelected)
    }

    /// Committing in a terminal takes the files away before or after history
    /// has the commit, and the new commit is selected either way.
    @Test(arguments: [true, false]) func committingElsewhereSelectsTheNewCommit(filesGoFirst: Bool) async throws {
        let (model, worktrees) = try await makeModel(branches: ["one"])
        try Data("new\n".utf8).write(to: URL(filePath: worktrees[0].path + "/new.txt"))
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 1)
        model.selectWorkingTreeRow()
        await model.selectedChanges.loading?.value
        let old = try #require(model.history?.refs.head)
        let git = try await TestGit.make()
        _ = try await git.run(GitCommand("add", "new.txt", in: worktrees[0].path))
        _ = try await git.run(GitCommand(
            "-c", "user.name=Ana", "-c", "user.email=ana@example.com", "commit", "--quiet", "--message=New", in: worktrees[0].path
        ))

        if filesGoFirst {
            model.show(uncommittedFiles: 0)
            #expect(model.selectedCommit.id == old)
        }
        model.reload()
        await model.load()
        if !filesGoFirst {
            #expect(model.selectedChanges.isSelected)
            model.show(uncommittedFiles: 0)
        }
        let new = try #require(model.history?.refs.head)
        #expect(new != old)
        #expect(!model.selectedChanges.isSelected)
        #expect(model.selectedCommit.id == new)
        #expect(model.selectedRows == [0])

        // What's selected afterward stays as later commits come.
        model.selectRow(1)
        model.reload()
        await model.load()
        #expect(model.selectedCommit.id == old)
    }

    // MARK: Going from one worktree to another

    /// The model of another worktree, which takes the history on screen.
    private func model(of worktree: LiveWorktree, after shown: RepositoryModel) -> RepositoryModel {
        let model = RepositoryModel(session: shown.session, worktree: worktree.path, keepsCommitGraphCurrent: { false })
        model.takeHistory(from: shown)
        return model
    }

    /// What the rows of history show, besides the badges and the ring that say
    /// where you are.
    private func graph(_ model: RepositoryModel) -> [LaneLayout.Row?] {
        (0..<model.rowCount).map { model.rowContent($0).lanes }
    }

    @Test func theGraphStaysStillAsAWorktreeOpens() async throws {
        var (first, worktrees) = try await makeModel(branches: ["one", "two"], detached: true)
        // Real ones, since git is asked about them as soon as they're selected.
        for index in worktrees.indices where index != 1 {
            worktrees[index].facts.uncommittedFiles = index + 1
            for file in 0...index { try Data("new\n".utf8).write(to: URL(filePath: worktrees[index].path + "/new\(file).txt")) }
        }
        first.show(liveWorktrees: worktrees)
        first.show(uncommittedFiles: 1)
        first.selectWorkingTreeRow()
        let last = try #require(worktrees.last)
        let before = graph(first)

        let second = model(of: last, after: first)
        // It's there at once, with nothing left to load, and the same.
        #expect(second.phase.isReady)
        #expect(second.worktreeRows == first.worktreeRows)
        #expect(graph(second) == before)
        // The row someone clicked is its own now, with its files, which it
        // doesn't have to wait for git for.
        let own = try row(of: last, in: second)
        #expect(second.workingTreeRow == own)
        #expect(second.selectedRows == [own])
        #expect(second.selectedChanges.isSelected)
        #expect(second.uncommittedFiles == 4)
        #expect(second.worktreeRows.places.rows.map { second.rowContent($0).subject } == first.worktreeRows.places.rows.map { first.rowContent($0).subject })
        let version = second.history?.refs
        await second.load()
        // What git says about the files changes nothing either.
        await second.selectedChanges.loading?.value
        #expect(second.history?.refs == version)
        #expect(second.history?.refs == (try await second.session.refs(in: last.path)))
        #expect(graph(second) == before)

        // And back again.
        first.takeHistory(from: second)
        #expect(first.selectedRows == [try #require(first.workingTreeRow)])
        #expect(graph(first) == before)
    }

    /// A worktree with nothing going on has no row, so the commit it's on is
    /// selected.
    @Test func aWorktreeWithNoRowSelectsItsCommit() async throws {
        var (first, worktrees) = try await makeModel(branches: ["one"], detached: true)
        worktrees[0].facts.uncommittedFiles = 1
        first.show(liveWorktrees: worktrees)
        first.show(uncommittedFiles: 1)
        for worktree in worktrees.dropFirst() {
            let model = model(of: worktree, after: first)
            #expect(!model.selectedChanges.isSelected)
            #expect(model.selectedCommit.id == worktree.facts.worktree.head)
            #expect(model.selectedRows.count == 1)
            #expect(model.worktreeRows.folders == [worktrees[0].path])
            #expect(model.history?.refs.currentBranch == worktree.facts.worktree.branch)
        }
    }

    /// The row of a clean worktree whose agent finishes goes, even while it's
    /// selected, and the commit the worktree is on takes its place. When the
    /// agent starts again before anything else is selected, its row is
    /// selected again (decision 193).
    @Test func aRowWithNothingInItGivesWayToItsCommit() async throws {
        var (first, worktrees) = try await makeModel(branches: ["one"])
        let head = try #require(worktrees[1].facts.worktree.head)
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        first.show(liveWorktrees: worktrees)
        let second = model(of: worktrees[1], after: first)
        let own = try row(of: worktrees[1], in: second)
        #expect(second.workingTreeRow == own)
        #expect(second.selectedRows == [own])
        #expect(second.agentWords(atRow: own) != nil)

        worktrees[1].agent = Self.worktree("a", agent: .finished(failed: false)).agent
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == nil)
        #expect(!second.selectedChanges.isSelected)
        #expect(second.selectedCommit.id == head)
        #expect(second.selectedRows.count == 1)
        #expect(second.selectedRows.first.flatMap(second.commit(atRow:)) == head)

        // Its next turn brings the row back, selected.
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == own)
        #expect(second.selectedRows == [own])
        #expect(second.selectedChanges.isSelected)

        // An agent that moves to another folder takes the row with it too.
        worktrees[1].agent = nil
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == nil)
        #expect(second.selectedCommit.id == head)

        // Once someone has selected something else, the row comes back
        // without taking the selection, below the commit selected here.
        second.selectRow(0)
        let commit = try #require(second.selectedCommit.id)
        #expect(commit != head)
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == own)
        #expect(!second.selectedChanges.isSelected)
        #expect(second.selectedCommit.id == commit)
        #expect(second.selectedRows == [0])
    }

    /// Going to a worktree whose agent finished, as the title row's `1 finished`
    /// does, while the sidebar still counts files there, ends on the commit
    /// it's on once git finds none (decision 193).
    @Test func aFinishedAgentsWorktreeEndsOnItsCommit() async throws {
        var (first, worktrees) = try await makeModel(branches: ["one"])
        let head = try #require(worktrees[1].facts.worktree.head)
        worktrees[1].facts.uncommittedFiles = 1
        worktrees[1].agent = Self.worktree("a", agent: .finished(failed: false)).agent
        first.show(liveWorktrees: worktrees)
        let second = model(of: worktrees[1], after: first)
        second.show(uncommittedFiles: 0)
        #expect(second.workingTreeRow == nil)
        #expect(!second.selectedChanges.isSelected)
        #expect(second.selectedCommit.id == head)
    }

}

/// How the list treats the worktrees' rows among the commits'.
@Suite(.timeLimit(.minutes(1)))
struct CommitTableWorktreeRowsTests {
    /// A list in a window that's never on screen, whose first rows are
    /// worktrees'.
    @MainActor final class List {
        var inserted = InsertedRows(atTop: 3)
        var labels: [Int: NSView] = [:]
        var hasSubjects = true
        var selected: [IndexSet] = []
        private(set) lazy var controller = CommitTableController(source: CommitTableController.Source(
            count: { [unowned self] in inserted.count + 200 },
            content: { [unowned self] row in
                let commit = inserted.commit(atRow: row)
                return CommitRowContent(shortID: "", subject: hasSubjects ? "\(commit ?? -1)" : nil, isWorkingTree: commit == nil)
            },
            loadText: { _ in [] },
            selectRows: { [unowned self] in selected.append($0) }
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled], backing: .buffered, defer: false)

        init() {
            controller.source.insertedRows = { [unowned self] in inserted }
            controller.source.label = { [unowned self] in labels[$0] }
            window.isReleasedWhenClosed = false
            window.contentView = controller.scrollView
            controller.reloadData()
            controller.scrollView.layoutSubtreeIfNeeded()
        }

        var table: NSTableView { controller.scrollView.documentView as! NSTableView }

        func propose(_ rows: IndexSet) -> IndexSet {
            controller.tableView(table, selectionIndexesForProposedSelection: rows)
        }

        func cell(_ row: Int) -> CommitCellView? {
            table.view(atColumn: 0, row: row, makeIfNecessary: true) as? CommitCellView
        }
    }

    @Test func noneOfThemIsOneOfSeveral() {
        let list = List()
        list.controller.select(row: 0)
        #expect(list.propose(IndexSet(0...5)) == IndexSet(3...5))
        #expect(list.propose([0, 1]) == [1])
        list.controller.select(rows: [4, 5])
        #expect(list.propose([1, 4, 5]) == [1])
        #expect(list.propose([1]) == [1])
        #expect(list.propose([4, 6]) == [4, 6])
        // Wherever they are among the commits.
        list.inserted = InsertedRows(above: [nil, 3])
        list.controller.reloadData()
        list.controller.select(row: 2)
        #expect(list.propose(IndexSet(2...6)) == [2, 3, 5, 6])
        #expect(list.propose([2, 4]) == [4])
    }

    /// Someone who has scrolled down to read keeps the same commits in view,
    /// whether rows come and go above them or among them.
    @Test func commitsStayInPlaceAsRowsComeAndGo() throws {
        let list = List()
        let clipView = list.controller.scrollView.contentView
        clipView.scroll(to: NSPoint(x: 0, y: 50 * CommitCellView.height + 7))
        func firstCommit() -> Int? { list.inserted.commit(atRow: list.controller.rowsInView.lowerBound) }
        let first = try #require(firstCommit())
        list.inserted = InsertedRows(atTop: 5)
        list.controller.reloadData()
        #expect(firstCommit() == first)
        #expect(clipView.bounds.minY == 52 * CommitCellView.height + 7)
        list.inserted = InsertedRows(atTop: 1)
        list.controller.reloadData()
        #expect(clipView.bounds.minY == 48 * CommitCellView.height + 7)
        // One right above a commit further up moves the ones in view down a
        // row, and one further down moves none of them.
        list.inserted = InsertedRows(above: [nil, 20, 120])
        list.controller.reloadData()
        #expect(firstCommit() == first)
        #expect(clipView.bounds.minY == 49 * CommitCellView.height + 7)
    }

    /// At the top of the list, a new row is there to see.
    @Test func theTopOfTheListStaysAtTheTop() {
        let list = List()
        let clipView = list.controller.scrollView.contentView
        let top = clipView.bounds.minY
        list.inserted = InsertedRows(atTop: 4)
        list.controller.reloadData()
        #expect(clipView.bounds.minY == top)
    }

    /// A view in a row isn't taken out and put back while the rows stay, which
    /// would start over what moves in it.
    @Test func aLabelStaysInItsRowAsTheRowsChange() throws {
        let list = List()
        let label = NSView()
        list.labels[1] = label
        list.controller.reloadData()
        let cell = try #require(list.cell(1))
        #expect(label.superview === cell)
        // After the row's subject, which stays.
        let layout = CommitRowLayout(content: try #require(cell.content), size: cell.bounds.size)
        #expect(label.frame.minX > layout.subjectX + CommitRowLayout.bodyGap)
        #expect(label.frame.maxX == layout.subjectMaxX)
        // With no subject, it starts where one would.
        list.hasSubjects = false
        list.controller.reloadData()
        #expect(label.frame.minX == layout.subjectX)
        list.hasSubjects = true
        list.controller.reloadData()
        #expect(label.superview === cell)
        #expect(list.cell(1) === cell)
        list.labels = [:]
        list.controller.reloadData()
        #expect(label.superview == nil)
    }
}
