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

/// The rows at the top of history for the worktrees that have something going
/// on (decision 176).
@Suite(.timeLimit(.minutes(1)))
struct LiveRowsTests {
    static func worktree(_ path: String, files: Int = 0, agent: AgentPhase? = nil, hasConflicts: Bool = false, branch: String? = nil) -> LiveWorktree {
        let worktree = Worktree(path: path, branch: branch.map { Ref.branchPrefix + $0 })
        let line = agent.flatMap { phase in
            AgentLine([WorktreeAgent(id: SessionKey(host: .claude, id: path), host: .claude, phase: phase, since: .now, activity: "Run the tests")])
        }
        return LiveWorktree(facts: WorktreeFacts(worktree: worktree, uncommittedFiles: files, hasConflicts: hasConflicts, agent: line?.summary), agent: line)
    }

    private func rows(_ worktrees: [LiveWorktree], keeping kept: Set<String> = [], limit: Int = 3, showsAll: Bool = false) -> [TopRow] {
        TopRow.rows(for: worktrees, keeping: kept, limit: limit, showsAll: showsAll)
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

    @Test func everyWorktreeHasARowWhileTheyFit() {
        let worktrees = ["a", "b", "c"].map { Self.worktree($0, files: 1) }
        #expect(rows(worktrees) == [.worktree("a"), .worktree("b"), .worktree("c")])
        #expect(rows(worktrees, showsAll: true) == [.worktree("a"), .worktree("b"), .worktree("c")])
    }

    /// The last row says how many more there are, and the rest stay in git's
    /// order, whichever of them needs someone most.
    @Test func theRowsThatNeedSomeoneStayPastTheLimit() {
        let worktrees = [
            Self.worktree("files", files: 1),
            Self.worktree("finished", files: 1, agent: .finished(failed: false)),
            Self.worktree("working", agent: .working),
            Self.worktree("conflict", files: 1, hasConflicts: true),
            Self.worktree("waiting", agent: .waiting(.permission)),
        ]
        #expect(rows(worktrees) == [.worktree("conflict"), .worktree("waiting"), .more(3)])
        #expect(rows(worktrees, limit: 4) == [.worktree("working"), .worktree("conflict"), .worktree("waiting"), .more(2)])
        // A clean jj workspace keeps its row once its agent finishes, and
        // gives way to files.
        #expect(Self.worktree("clean", agent: .finished(failed: false)).urgency > worktrees[0].urgency)
        #expect(rows(worktrees, showsAll: true) == worktrees.map { .worktree($0.path) } + [.fewer])
    }

    @Test func aWorktreeSomeoneOpenedStays() {
        let worktrees = ["a", "b", "c", "d", "e"].map { Self.worktree($0, agent: .working) }
        #expect(rows(worktrees, keeping: ["d"]) == [.worktree("a"), .worktree("d"), .more(3)])
        // Even when there's more of them than rows.
        #expect(rows(worktrees, keeping: ["b", "c", "d"]) == [.worktree("b"), .worktree("c"), .worktree("d"), .more(2)])
        #expect(rows(worktrees, keeping: ["a", "b", "c", "d", "e"]) == worktrees.map { .worktree($0.path) })
    }

    /// However many rows someone has opened, an agent that waits isn't folded
    /// away.
    @Test func aWorktreeWhereAnAgentWaitsStays() {
        var worktrees = ["a", "b", "c", "d"].map { Self.worktree($0, files: 1) }
        worktrees.append(Self.worktree("waiting", agent: .waiting(.permission)))
        #expect(rows(worktrees, keeping: ["a", "c"]) == [.worktree("a"), .worktree("c"), .worktree("waiting"), .more(2)])
        worktrees.append(Self.worktree("asking", agent: .waiting(.question)))
        #expect(rows(worktrees, keeping: ["a"]) == [.worktree("a"), .worktree("waiting"), .worktree("asking"), .more(3)])
    }

    @Test func theFoldRowSaysHowManyMore() {
        #expect(RepositoryModel.foldTitle(.more(1), isJJ: false) == "1 more worktree")
        #expect(RepositoryModel.foldTitle(.more(4), isJJ: true) == "4 more workspaces")
        #expect(RepositoryModel.foldTitle(.fewer, isJJ: false) == "Show fewer worktrees")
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

    @Test func eachWorktreeWithFilesHasARowInGitsOrder() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two"])
        let commits = model.rowCount
        model.show(liveWorktrees: worktrees)
        #expect(model.rowCount == commits)

        worktrees[2].facts.uncommittedFiles = 2
        worktrees[2].stagedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.topRows == [.worktree(worktrees[2].path)])
        let two = model.rowContent(0)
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
        #expect(model.topRows == [.worktree(worktrees[1].path), .worktree(worktrees[2].path)])
        // Each has a line of its own, down to the same commit.
        let columns = [model.rowContent(0), model.rowContent(1)].compactMap(\.lanes?.column)
        #expect(Set(columns).count == 2)
        #expect(model.otherWorktree(atRow: 0) == worktrees[1].path)
        #expect(model.otherWorktree(atRow: 2) == nil)
    }

    /// This worktree's row says the same as the others'. Its dot has no ring,
    /// since `HEAD` is on the commit its line runs to, and it's the only row
    /// whose changes the panels show.
    @Test func thisWorktreesRowIsAmongThem() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 3, staged: 2)
        #expect(model.topRows == worktrees.map { .worktree($0.path) })
        #expect(model.workingTreeRow == 0)
        let own = model.rowContent(0)
        #expect(own.subject == "3 changed files")
        #expect(own.badges.isEmpty)
        #expect(!own.isCurrent)
        #expect((model.rowOffset..<model.rowCount).contains { model.rowContent($0).isCurrent })
        #expect(model.rowContent(1).badges.isEmpty)
        #expect(model.otherWorktree(atRow: 0) == nil)
    }

    @Test func aRepositoryWithOneWorktreeDoesntNameIt() async throws {
        let (model, worktrees) = try await makeModel(branches: [])
        model.show(liveWorktrees: worktrees)
        model.show(uncommittedFiles: 1)
        #expect(model.rowContent(0).spokenText == "1 changed file")
    }

    /// How many files are uncommitted comes before what an agent says, so an
    /// agent that starts or stops moves nothing (decision 181).
    @Test func anAgentsWordsFollowTheFiles() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.uncommittedFiles = 2
        model.show(liveWorktrees: worktrees)
        #expect(model.agentWords(atRow: 0) == nil)
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        let version = model.historyVersion
        model.show(liveWorktrees: worktrees)
        #expect(model.historyVersion != version)
        let row = model.rowContent(0)
        #expect(row.subject == "2 changed files")
        #expect(model.agentWords(atRow: 0)?.words == "Run the tests")
        #expect(row.spokenText.hasPrefix("one, 2 changed files, Claude Code is working"))

        worktrees[1].facts.hasConflicts = true
        worktrees[1].facts.unfinished = UnfinishedWork(work: .merge, conflicts: 1)
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(0).subject == "Merging · 1 conflict")
        #expect(model.rowContent(0).isWarning)
        #expect(model.agentWords(atRow: 0) != nil)
    }

    @Test func anAgentGivesAWorktreeWithNoChangesARow() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"], detached: true)
        let line = Self.worktree("a", agent: .working).agent
        let detached = try #require(worktrees.firstIndex { $0.facts.worktree.branch == nil })
        worktrees[detached].agent = line
        worktrees[detached].facts.agent = line?.summary
        model.show(liveWorktrees: worktrees)
        #expect(model.topRows == [.worktree(worktrees[detached].path)])
        let row = model.rowContent(0)
        #expect(row.dot == .small)
        // It's no commit either, so its line is dashed (decision 190).
        #expect(row.lanes?.lines.map(\.isDashed) == [true])
        #expect(row.badges.isEmpty)
        // The smaller dot says that nothing's uncommitted, so the row starts
        // with what the agent does (decision 188).
        #expect(row.subject == nil)
        #expect(model.agentLeads(in: worktrees[detached]))
        #expect(row.spokenText.hasPrefix("\(worktrees[detached].facts.worktree.title), Claude Code is working"))
        #expect(row.spokenName == worktrees[detached].facts.worktree.title)
        #expect(model.agentWords(atRow: 0)?.words == "Run the tests")
        #expect(row.body?.hasPrefix("Claude Code is working") == true)

        // The row goes once the agent finishes, and stays if it left files.
        let finished = Self.worktree("a", agent: .finished(failed: false)).agent
        worktrees[detached].agent = finished
        worktrees[detached].facts.agent = finished?.summary
        model.show(liveWorktrees: worktrees)
        #expect(model.topRows.isEmpty)
        worktrees[detached].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.topRows == [.worktree(worktrees[detached].path)])
        #expect(model.rowContent(0).subject == "1 changed file")
        #expect(!model.agentLeads(in: worktrees[detached]))
        #expect(model.agentWords(atRow: 0)?.words == "Run the tests")
    }

    /// What's underway still comes before the agent, with no files to count.
    @Test func aMergeWithNoChangesComesBeforeTheAgent() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        worktrees[1].facts.unfinished = UnfinishedWork(work: .merge, conflicts: 0)
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(0).subject == "Merging")
        #expect(!model.agentLeads(in: worktrees[1]))
    }

    /// A clean jj workspace's row starts with its badge, then has the agent.
    @Test func aCleanWorkspacesAgentFollowsItsBadge() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one"])
        worktrees[1].facts.worktree.jjWorkspace = "one"
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(0).subject == "No changes")
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(0).subject == nil)
        #expect(model.rowContent(0).badges.map(\.title) == ["one@"])
        worktrees[1].agent = Self.worktree("a", agent: .finished(failed: false)).agent
        model.show(liveWorktrees: worktrees)
        #expect(model.rowContent(0).subject == "No changes")
        #expect(model.agentWords(atRow: 0) == nil)
    }

    /// The commit someone reads stays selected as rows come and go above it.
    @Test func theSelectionStaysOnItsCommit() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two"])
        model.show(liveWorktrees: worktrees)
        model.selectRow(2)
        let commit = try #require(model.commit(atRow: 2))
        worktrees[1].facts.uncommittedFiles = 1
        worktrees[2].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.selectedRows == [4])
        #expect(model.commit(atRow: 4) == commit)
        worktrees[1].facts.uncommittedFiles = 0
        model.show(liveWorktrees: worktrees)
        #expect(model.selectedRows == [3])
        #expect(model.commit(atRow: 3) == commit)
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
        #expect(model.selectedRows == [0])
        worktrees[0].facts.uncommittedFiles = 1
        model.show(liveWorktrees: worktrees)
        #expect(model.workingTreeRow == 1)
        #expect(model.selectedRows == [1])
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
        #expect(second.topRows == first.topRows)
        #expect(graph(second) == before)
        // The row someone clicked is its own now, with its files, which it
        // doesn't have to wait for git for.
        #expect(second.workingTreeRow == 2)
        #expect(second.selectedRows == [2])
        #expect(second.selectedChanges.isSelected)
        #expect(second.uncommittedFiles == 4)
        #expect((0..<second.rowOffset).map { second.rowContent($0).subject } == (0..<first.rowOffset).map { first.rowContent($0).subject })
        let version = second.history?.refs
        await second.load()
        // What git says about the files changes nothing either.
        await second.selectedChanges.loading?.value
        #expect(second.history?.refs == version)
        #expect(second.history?.refs == (try await second.session.refs(in: last.path)))
        #expect(graph(second) == before)

        // And back again.
        first.takeHistory(from: second)
        #expect(first.selectedRows == [0])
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
            #expect(model.topRows == [.worktree(worktrees[0].path)])
            #expect(model.history?.refs.currentBranch == worktree.facts.worktree.branch)
        }
    }

    /// Opening a worktree whose row stays only because someone opened it, or
    /// going back, folds nothing.
    @Test func openingAWorktreeFoldsNoRow() async throws {
        var (first, worktrees) = try await makeModel(branches: ["one", "two", "three", "four"])
        for index in worktrees.indices { worktrees[index].facts.uncommittedFiles = 1 }
        first.topRowLimit = 4
        first.show(liveWorktrees: worktrees)
        first.show(uncommittedFiles: 1)
        #expect(first.topRows.map(\.worktree) == [worktrees[0].path, worktrees[1].path, worktrees[2].path, nil])
        let second = model(of: worktrees[2], after: first)
        #expect(second.topRows == first.topRows)
        // One that was folded comes out, and the ones opened before it stay.
        let third = model(of: worktrees[4], after: second)
        #expect(third.topRows.compactMap(\.worktree).contains(worktrees[4].path))
        #expect(third.topRows.compactMap(\.worktree).contains(worktrees[0].path))
        #expect(third.topRows.compactMap(\.worktree).contains(worktrees[2].path))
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
        #expect(second.workingTreeRow == 0)
        #expect(second.selectedRows == [0])
        #expect(second.agentWords(atRow: 0) != nil)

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
        #expect(second.workingTreeRow == 0)
        #expect(second.selectedRows == [0])
        #expect(second.selectedChanges.isSelected)

        // An agent that moves to another folder takes the row with it too.
        worktrees[1].agent = nil
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == nil)
        #expect(second.selectedCommit.id == head)

        // Once someone has selected something else, the row comes back
        // without taking the selection.
        second.selectRow(0)
        let commit = try #require(second.selectedCommit.id)
        #expect(commit != head)
        worktrees[1].agent = Self.worktree("a", agent: .working).agent
        second.show(liveWorktrees: worktrees)
        #expect(second.workingTreeRow == 0)
        #expect(!second.selectedChanges.isSelected)
        #expect(second.selectedCommit.id == commit)
        #expect(second.selectedRows == [1])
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

    @Test func theFoldRowOpensAndCloses() async throws {
        var (model, worktrees) = try await makeModel(branches: ["one", "two", "three", "four"])
        for index in worktrees.indices where index > 0 { worktrees[index].facts.uncommittedFiles = 1 }
        model.topRowLimit = RepositoryModel.mostTopRowsWhenShort
        model.show(liveWorktrees: worktrees)
        #expect(model.topRows == [.worktree(worktrees[1].path), .worktree(worktrees[2].path), .more(2)])
        #expect(model.isFoldRow(2))
        #expect(model.rowContent(2).fold == .folded)
        #expect(model.rowContent(2).subject == "2 more worktrees")
        #expect(model.rowContent(2).dot == .none)
        model.toggleTopRows()
        #expect(model.rowOffset == 5)
        #expect(model.rowContent(4).fold == .open)
        model.toggleTopRows()
        #expect(model.rowOffset == 3)
        // With room beside the panels, all of them fit.
        model.topRowLimit = RepositoryModel.mostTopRows
        #expect(model.topRows == worktrees.dropFirst().map { .worktree($0.path) })
    }
}

/// How the list treats the rows above the first commit.
@Suite(.timeLimit(.minutes(1)))
struct CommitTableTopRowsTests {
    /// A list in a window that's never on screen, whose first rows are
    /// worktrees', with a fold row after them.
    @MainActor final class List {
        var before = 3
        var labels: [Int: NSView] = [:]
        var hasSubjects = true
        var selected: [IndexSet] = []
        private(set) lazy var controller = CommitTableController(source: CommitTableController.Source(
            count: { [unowned self] in before + 200 },
            content: { [unowned self] row in
                var content = CommitRowContent(shortID: "", subject: hasSubjects ? "\(row - before)" : nil, isWorkingTree: row < before)
                if row == before - 1 { content.fold = .folded }
                return content
            },
            loadText: { _ in [] },
            selectRows: { [unowned self] in selected.append($0) }
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled], backing: .buffered, defer: false)

        init() {
            controller.source.rowsBeforeCommits = { [unowned self] in before }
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
    }

    @Test func theFoldRowCantBeSelected() {
        let list = List()
        list.controller.select(row: 1)
        #expect(list.propose([2]) == [1])
        list.controller.select(rows: [4, 5])
        #expect(list.propose([2, 4, 5]) == [4, 5])
    }

    /// Someone who has scrolled down to read keeps the same commits in view.
    @Test func commitsStayInPlaceAsRowsComeAndGo() throws {
        let list = List()
        let clipView = list.controller.scrollView.contentView
        clipView.scroll(to: NSPoint(x: 0, y: 50 * CommitCellView.height + 7))
        let first = list.controller.rowsInView.lowerBound - list.before
        list.before = 5
        list.controller.reloadData()
        #expect(list.controller.rowsInView.lowerBound - list.before == first)
        #expect(clipView.bounds.minY == 52 * CommitCellView.height + 7)
        list.before = 1
        list.controller.reloadData()
        #expect(clipView.bounds.minY == 48 * CommitCellView.height + 7)
    }

    /// At the top of the list, a new row is there to see.
    @Test func theTopOfTheListStaysAtTheTop() {
        let list = List()
        let clipView = list.controller.scrollView.contentView
        let top = clipView.bounds.minY
        list.before = 4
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
