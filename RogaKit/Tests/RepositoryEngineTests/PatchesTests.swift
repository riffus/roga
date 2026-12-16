import Foundation
import GitCore
import GitRunner
import TestSupport
import Testing
@testable import RepositoryEngine

/// Reading every file's patch with one git, against real git. Each has to be what
/// reading the file on its own gives.
@Suite(.timeLimit(.minutes(1)))
struct PatchesTests {
    private func makeRepository() async throws -> (RepositorySession, String) {
        let repository = try makeTemporaryFolder() + "/repository"
        try FileManager.default.createDirectory(atPath: repository, withIntermediateDirectories: true)
        try await runGit("init", "--quiet", "--initial-branch=main", in: repository)
        try await runGit("config", "user.name", "Ana", in: repository)
        try await runGit("config", "user.email", "ana@example.com", in: repository)
        // Neither may change what the two sides are called.
        try await runGit("config", "diff.noprefix", "true", in: repository)
        try await runGit("config", "diff.mnemonicPrefix", "true", in: repository)
        let lines = (1...60).map { "line \($0)\n" }.joined()
        for path in ["a.txt", "b b/c.txt", "deleted.txt", "moved.txt", "kind.txt", "naïve.txt", "mode.sh", "both.txt"] {
            try write(path + "\n" + lines, to: path, in: repository)
        }
        try write("\0\u{1}\u{2}", to: "picture.png", in: repository)
        try await runGit("add", "--all", in: repository)
        try await runGit("commit", "--quiet", "--message=First", in: repository)
        return (try await openSession(repository), repository)
    }

    private func write(_ text: String, to path: String, in repository: String) throws {
        let file = URL(filePath: repository + "/" + path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    /// Changes every file in a way of its own.
    private func change(_ repository: String) async throws {
        let lines = (1...60).map { $0 == 5 || $0 == 50 ? "changed \($0)\n" : "line \($0)\n" }.joined()
        try write("a.txt\n" + lines + "diff --git a/x b/x\n", to: "a.txt", in: repository)
        try write("b b/c.txt\n" + lines, to: "b b/c.txt", in: repository)
        try write("naïve.txt\n" + lines, to: "naïve.txt", in: repository)
        try write("both.txt\n" + lines, to: "both.txt", in: repository)
        try write("\0\u{3}", to: "picture.png", in: repository)
        try write("added\nno newline", to: "added.txt", in: repository)
        try FileManager.default.removeItem(atPath: repository + "/deleted.txt")
        try FileManager.default.removeItem(atPath: repository + "/kind.txt")
        try FileManager.default.createSymbolicLink(atPath: repository + "/kind.txt", withDestinationPath: "a.txt")
        try await runGit("mv", "moved.txt", "folder-moved.txt", in: repository)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: repository + "/mode.sh")
    }

    private func all(_ session: RepositorySession, _ files: [DiffFile], _ source: PatchSource, wholeFile: Bool = false) async throws -> [String: FilePatch] {
        var patches: [String: FilePatch] = [:]
        for try await batch in session.patches(of: files, from: source, wholeFile: wholeFile) {
            patches.merge(batch) { _, new in new }
        }
        return patches
    }

    /// Checks each patch against the one that's read on its own.
    private func expectSame(_ patches: [String: FilePatch], _ files: [DiffFile], _ source: PatchSource, _ session: RepositorySession, wholeFile: Bool = false) async throws {
        for file in files {
            guard let patch = patches[file.path] else { continue }
            let alone = try await session.patch(of: file, from: source, wholeFile: wholeFile)
            #expect(patch.lines.map(\.kind) == alone.lines.map(\.kind), "\(file.path)")
            #expect(patch.lines.map { patch.text(of: $0) } == alone.lines.map { alone.text(of: $0) }, "\(file.path)")
            #expect(patch.lines.map(\.newNumber) == alone.lines.map(\.newNumber), "\(file.path)")
            #expect(patch.isBinary == alone.isBinary, "\(file.path)")
            #expect(patch.hunkCount == 0 || patch.hunk(at: 0) == alone.hunk(at: 0), "\(file.path)")
        }
    }

    @Test(arguments: [false, true]) func readsEveryFileOfACommitAtOnce(wholeFile: Bool) async throws {
        let (session, repository) = try await makeRepository()
        try await change(repository)
        try await runGit("add", "--all", in: repository)
        try await runGit("commit", "--quiet", "--message=Second", in: repository)
        let commit = try #require(ObjectID(hex: try await runGit("rev-parse", "HEAD", in: repository)))
        let files = try await session.changedFiles(in: commit)
        #expect(files.count == 10)

        let patches = try await all(session, files, .commit(commit), wholeFile: wholeFile)
        // git writes the name that isn't ASCII in quotes, so it's read on its own.
        #expect(Set(files.map(\.path)).subtracting(patches.keys) == ["naïve.txt"])
        try await expectSame(patches, files, .commit(commit), session, wholeFile: wholeFile)
        // The link that was a file has both of its halves.
        #expect(patches["kind.txt"]?.hunkCount == 2)
        #expect(patches["a.txt"]?.hunkCount == (wholeFile ? 1 : 3))

        let parent = try #require(ObjectID(hex: try await runGit("rev-parse", "HEAD~1", in: repository)))
        let source = PatchSource.commits(from: parent, to: commit)
        try await expectSame(try await all(session, files, source), files, source, session)
        let added = try await session.changedFiles(in: parent)
        try await expectSame(try await all(session, added, .commit(parent)), added, .commit(parent), session)
    }

    @Test func readsAWorktreesListsEachAtOnce() async throws {
        let (session, repository) = try await makeRepository()
        try await change(repository)
        try await runGit("add", "a.txt", "both.txt", in: repository)
        try write("both.txt\nshorter\n", to: "both.txt", in: repository)
        let changes = try await session.changes(in: repository)
        for group in [WorktreeChanges.Group.staged, .unstaged] {
            let source = PatchSource.worktree(path: repository, group: group, head: changes.head)
            let patches = try await all(session, changes[group], source)
            #expect(patches["both.txt"] != nil)
            try await expectSame(patches, changes[group], source, session)
        }
        // git compares these one at a time.
        let untracked = PatchSource.worktree(path: repository, group: .untracked, head: changes.head)
        #expect(!changes.untracked.isEmpty)
        #expect(try await all(session, changes.untracked, untracked).isEmpty)
    }

    @Test func leavesOutWhatComesAfterTheLimitAndSplitsTheRest() async throws {
        let (session, repository) = try await makeRepository()
        for number in 10..<40 {
            try write((1...2_000).map { "\(number) \($0)\n" }.joined(), to: "long/\(number).txt", in: repository)
        }
        try await runGit("add", "--all", in: repository)
        try await runGit("commit", "--quiet", "--message=Long", in: repository)
        let commit = try #require(ObjectID(hex: try await runGit("rev-parse", "HEAD", in: repository)))
        let files = try await session.changedFiles(in: commit)
        let command = try #require(PatchesLoader.command(for: .commit(commit), wholeFile: false, format: .sha1, directory: repository))
        let git = try await TestGit.make()

        var batches: [[String: FilePatch]] = []
        try await PatchesLoader.read(files, with: command, git: git, batchSize: 100_000) { batches.append($0) }
        #expect(batches.count > 2)
        #expect(batches.reduce(0) { $0 + $1.count } == files.count)
        #expect(batches.joined().allSatisfy { $0.value.lines.count == 2_001 })

        var some: [String: FilePatch] = [:]
        try await PatchesLoader.read(files, with: command, git: git, limit: 400_000) { some.merge($0) { $1 } }
        #expect(some.count > 0 && some.count < files.count)
        #expect(some.values.allSatisfy { $0.lines.count == 2_001 })
    }
}
