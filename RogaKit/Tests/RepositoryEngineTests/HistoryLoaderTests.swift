import CommitGraph
import Foundation
import GitCore
import GitRunner
import TestSupport
import Testing
@testable import RepositoryEngine

@Suite(.timeLimit(.minutes(1)))
struct HistoryLoaderTests {
    @Test(arguments: Fixture.History.allCases, [HistoryOrder.Sort.topological, .date])
    func ordersLikeGit(_ variant: Fixture.History, sort: HistoryOrder.Sort) async throws {
        let repository = try await variant.repository()
        let history = try #require(try await loadHistory(try await openSession(repository), sort: sort).last)
        #expect(history.isComplete)
        #expect(history.readCommitGraphFiles)
        #expect(history.sort == sort)
        #expect(history.ids == (try await gitOrder(sort, in: repository)))
    }

    /// History is the same rows with the same lines wherever it's read, with
    /// commits made in the same second and worktrees on no branch, so going
    /// from one worktree to another only changes where `HEAD` is (decision 176).
    @Test(arguments: [HistoryOrder.Sort.topological, .date])
    func isTheSameInEveryWorktree(sort: HistoryOrder.Sort) async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        let tree = try await runGit("rev-parse", "HEAD^{tree}", in: repository)
        // Siblings from the same second, whose order their tips' decides.
        for name in ["a", "b", "c"] {
            let commit = try await runGit("commit-tree", "-p", "HEAD", "-m", name, tree, in: repository)
            if name == "c" {
                try await runGit("worktree", "add", "--quiet", "--detach", repository + "-c", commit, in: repository)
            } else {
                try await runGit("worktree", "add", "--quiet", "-b", name, repository + "-" + name, commit, in: repository)
            }
        }
        let session = try await openSession(repository)
        let worktrees = try await session.worktrees()
        #expect(worktrees.count == 4)
        var histories: [History] = []
        for worktree in worktrees {
            var last: History?
            for try await history in session.history(in: worktree.path, sort: sort) { last = history }
            histories.append(try #require(last))
        }
        let first = histories[0]
        // The commit of the one on no branch is there, though no ref leads to it.
        #expect(first.refs.detachedHeads.count == 1)
        #expect(first.ids.contains(try #require(first.refs.detachedHeads.values.first)))
        for (worktree, history) in zip(worktrees, histories) {
            #expect(history.ids == first.ids)
            #expect((0..<history.rows.count).map { history.lanes.row($0) } == (0..<first.rows.count).map { first.lanes.row($0) })
            // And the first one's, seen from there, is what git reads there.
            let seen = first.seen(from: worktree)
            #expect(seen.refs == history.refs)
            #expect(seen.head.map(seen.graph.id(at:)) == history.head.map(history.graph.id(at:)))
            #expect(seen.refsByCommit.mapKeys(seen.graph.id(at:)) == history.refsByCommit.mapKeys(history.graph.id(at:)))
        }
    }

    @Test func yieldsTheFirstRowsFirst() async throws {
        let session = try await openSession(try await Fixture.History.single.repository())
        let snapshots = try await loadHistory(session, firstRows: 10)
        try #require(snapshots.count == 2)
        #expect(snapshots[0].rows.count == 10)
        #expect(!snapshots[0].isComplete)
        #expect(snapshots[1].isComplete)
        #expect(Array(snapshots[1].rows.prefix(10)) == snapshots[0].rows)
    }

    @Test func yieldsOnceWhenTheFirstRowsAreAll() async throws {
        let snapshots = try await loadHistory(try await openSession(try await Fixture.repository("basic")), firstRows: 10)
        #expect(snapshots.count == 1)
        #expect(snapshots.first?.isComplete == true)
    }

    @Test func addsCommitsNewerThanTheFile() async throws {
        let history = try #require(try await loadHistory(try await openSession(try await Fixture.History.stale.repository())).last)
        #expect(history.readCommitGraphFiles)
        #expect(history.graph.count > history.graph.storedCount)
        #expect(history.rows.count == history.graph.count)
    }

    @Test(arguments: [HistoryOrder.Sort.topological, .date])
    func asksGitWhenThereIsNoCommitGraph(sort: HistoryOrder.Sort) async throws {
        let repository = try await Fixture.repository("basic")
        let history = try #require(try await loadHistory(try await openSession(repository), sort: sort).last)
        #expect(!history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(sort, in: repository)))
    }

    @Test func ignoresTheFilesInAShallowRepository() async throws {
        // Fetching with a depth makes a repository shallow even when it has
        // every commit, so its commit-graph file has parents git now hides.
        let repository = try await copyRepository(try await Fixture.History.single.repository())
        try await runGit("commit-graph", "write", "--reachable", in: repository)
        try await runGit("fetch", "--quiet", "--depth=3", "origin", in: repository)

        let session = try await openSession(repository)
        #expect(session.location.isShallow)
        let history = try #require(try await loadHistory(session).last)
        #expect(!history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(.topological, in: repository)))
    }

    @Test func ignoresTheFilesWhenReplaceRefsChangeParents() async throws {
        let repository = try await copyRepository(try await Fixture.History.single.repository())
        try await runGit("commit-graph", "write", "--reachable", in: repository)
        try await runGit("replace", "--graft", "main~5", "main~20", in: repository)

        let history = try #require(try await loadHistory(try await openSession(repository)).last)
        #expect(!history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(.topological, in: repository)))
    }

    @Test func ignoresTheFilesWhenTheyreTurnedOffInGit() async throws {
        let repository = try await copyRepository(try await Fixture.History.single.repository())
        try await runGit("commit-graph", "write", "--reachable", in: repository)
        try await runGit("config", "core.commitGraph", "false", in: repository)

        let history = try #require(try await loadHistory(try await openSession(repository)).last)
        #expect(!history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(.topological, in: repository)))
    }

    @Test func failsLikeGitOnABadValueForTheSetting() async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        // git refuses to open a repository with this value, so set it after.
        let session = try await openSession(repository)
        try await runGit("config", "core.commitGraph", "maybe", in: repository)

        await #expect(throws: GitError.self) { try await loadHistory(session) }
    }

    @Test func ignoresDamagedFiles() async throws {
        let repository = try await copyRepository(try await Fixture.History.single.repository())
        try await runGit("commit-graph", "write", "--reachable", in: repository)
        let file = repository + "/.git/objects/info/commit-graph"
        try FileManager.default.removeItem(atPath: file)
        try Data(repeating: 0, count: 100).write(to: URL(filePath: file))

        let history = try #require(try await loadHistory(try await openSession(repository)).last)
        #expect(!history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(.topological, in: repository)))
    }

    @Test func showsRefsAtTheirCommits() async throws {
        let history = try #require(try await loadHistory(try await openSession(try await Fixture.repository("basic"))).last)
        func refs(at id: String) throws -> [String] {
            let commit = try #require(ObjectID(hex: id))
            let position = try #require(history.graph.position(of: commit))
            return history.refsByCommit[position]?.map(\.name) ?? []
        }
        #expect(history.refs.currentBranch == "refs/heads/main")
        #expect(history.head == history.graph.position(of: ObjectID(hex: Fixture.Basic.main)!))
        #expect(try refs(at: Fixture.Basic.main) == ["refs/heads/main"])
        #expect(try refs(at: Fixture.Basic.feature) == ["refs/heads/feature"])
        #expect(try refs(at: Fixture.Basic.mainHistory[2]) == ["refs/tags/v0.1"])
        #expect(try refs(at: Fixture.Basic.mainHistory[1]) == [])
    }

    @Test func ordersTheRefsAtACommit() async throws {
        // A clone has remote branches and origin/HEAD, which is left out
        // because origin/main is shown already.
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        try await runGit("branch", "a-branch", in: repository)
        try await runGit("tag", "v9", in: repository)

        let history = try #require(try await loadHistory(try await openSession(repository)).last)
        let head = try #require(history.head)
        #expect(history.refsByCommit[head]?.map(\.name) == [
            "refs/heads/main", "refs/heads/a-branch", "refs/remotes/origin/main", "refs/tags/v9",
        ])
    }

    /// A commit isn't pushed while no remote's branch leads to it, whichever
    /// local branch or tag does.
    @Test func findsTheCommitsThatArentPushed() async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        let tree = try await runGit("rev-parse", "HEAD^{tree}", in: repository)
        func unpushed() async throws -> Set<String> {
            let history = try #require(try await loadHistory(try await openSession(repository)).last)
            #expect(history.unpushedLines.isEmpty == history.unpushed.isEmpty)
            return Set(history.unpushed.map { history.graph.id(at: $0).hex })
        }
        for ref in try await runGit("for-each-ref", "--format=%(refname)", "refs/remotes", in: repository).split(separator: "\n") {
            try await runGit("update-ref", "-d", String(ref), in: repository)
        }
        // With no remote's branch, there's nowhere a commit could be missing from.
        #expect(try await unpushed().isEmpty)

        try await runGit("update-ref", "refs/remotes/origin/main", "main~1", in: repository)
        let mine = try await runGit("commit-tree", "-p", "main~1", "-m", "Mine", tree, in: repository)
        let tagged = try await runGit("commit-tree", "-p", mine, "-m", "Tagged", tree, in: repository)
        try await runGit("branch", "mine", mine, in: repository)
        try await runGit("tag", "tagged", tagged, in: repository)
        let expected = try await runGit("rev-list", "--branches", "--tags", "--not", "--remotes", in: repository)
        #expect(Set([mine, tagged, Fixture.Basic.main]).isSubset(of: try await unpushed()))
        #expect(try await unpushed() == Set(expected.split(separator: "\n").map(String.init)))

        // Another remote having them is enough.
        try await runGit("update-ref", "refs/remotes/fork/mine", tagged, in: repository)
        #expect(try await unpushed().isDisjoint(with: [mine, tagged]))
    }

    @Test func leavesOutTagsThatLeadToTrees() async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        try await runGit("commit-graph", "write", "--reachable", in: repository)
        try await runGit("tag", "light-tree", "main^{tree}", in: repository)
        try await runGit("tag", "--annotate", "--message=A tree", "annotated-tree", "main^{tree}", in: repository)
        try await runGit("pack-refs", "--all", in: repository)

        let log = CommandLog()
        let session = try await RepositorySession.open(containing: repository, git: try await TestGit.make(log: log))
        let history = try #require(try await loadHistory(session).last)
        #expect(history.readCommitGraphFiles)
        #expect(history.ids == (try await gitOrder(.topological, in: repository)))
        #expect(!history.refsByCommit.values.joined().contains { $0.name.hasSuffix("-tree") })
        // Every commit is in the file, so git rev-list has nothing to list.
        #expect(!log.entries.contains { $0.arguments.contains("rev-list") })
    }

    @Test func findsWhatAnnotatedTagsLeadTo() async throws {
        let session = try await openSession(try await Fixture.repository("basic"))
        let refs = try await session.refs()
        let tag = try #require(refs.refs.first { $0.name == "refs/tags/v0.1" })
        #expect(tag.target == ObjectID(hex: Fixture.Basic.tag))
        #expect(tag.peeled == ObjectID(hex: Fixture.Basic.mainHistory[2]))
        #expect(refs.head == ObjectID(hex: Fixture.Basic.main))
        #expect(refs.currentBranch == "refs/heads/main")
    }

    @Test func findsADetachedHead() async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        try await runGit("switch", "--quiet", "--detach", "main~1", in: repository)

        let history = try #require(try await loadHistory(try await openSession(repository)).last)
        #expect(history.refs.currentBranch == nil)
        #expect(history.refs.unbornBranch == nil)
        #expect(history.head == history.graph.position(of: ObjectID(hex: Fixture.Basic.mainHistory[1])!))
    }

    @Test func loadsARepositoryWithoutCommits() async throws {
        let repository = try makeTemporaryFolder()
        try await runGit("init", "--quiet", "--initial-branch=trunk", in: repository)
        let snapshots = try await loadHistory(try await openSession(repository))
        #expect(snapshots.count == 1)
        #expect(snapshots.first?.rows.isEmpty == true)
        #expect(snapshots.first?.isComplete == true)
        #expect(snapshots.first?.head == nil)
        // No ref names the branch yet, but HEAD does.
        #expect(snapshots.first?.refs.currentBranch == nil)
        #expect(snapshots.first?.refs.unbornBranch == "refs/heads/trunk")
    }

    @Test func namesAnOrphanBranchBeforeItsFirstCommit() async throws {
        let repository = try await copyRepository(try await Fixture.repository("basic"))
        try await runGit("switch", "--quiet", "--orphan", "fresh", in: repository)
        let refs = try await openSession(repository).refs()
        #expect(refs.head == nil)
        #expect(refs.currentBranch == nil)
        #expect(refs.unbornBranch == "refs/heads/fresh")
        // The other branches are still listed.
        #expect(refs.refs.contains { $0.name == "refs/heads/main" })
    }
}

private extension Dictionary {
    func mapKeys<Other: Hashable>(_ transform: (Key) -> Other) -> [Other: Value] {
        Dictionary<Other, Value>(uniqueKeysWithValues: map { (transform($0.key), $0.value) })
    }
}
