import Foundation
import GitCore
import GitRunner

/// Reads the patches of every file that a commit, a comparison or one list of a
/// worktree's changes has, with one git for all of them, for showing them in one
/// scroll (decision 189). One git for each file would take minutes for a
/// release of Linux, and this takes about three seconds.
///
/// It's only a faster way to what `RepositorySession.patch(of:from:wholeFile:)`
/// reads. A file it leaves out can still be read on its own: one whose name git
/// writes in quotes, and the ones that come after `limit`.
enum PatchesLoader {
    /// The most text to read. All 12,914 files that a release of Linux changes
    /// take 45 MB.
    static let limit = 64 << 20
    /// How much text goes out at once, after the first files. A large commit
    /// would otherwise update what's showing thousands of times.
    static let batchSize = 2 << 20

    private static let sectionStart = Array("diff --git ".utf8)

    /// The command that prints every file's patch, or nil where git has none:
    /// untracked files are compared one at a time, and a conflicted file shows
    /// its conflicts rather than a patch (decision 60).
    static func command(for source: PatchSource, wholeFile: Bool, format: ObjectFormat, directory: String) -> GitCommand? {
        // What the two sides are called says which file a section is about, so
        // it can't be left to the repository's settings.
        let patch = DiffLoader.patchArguments(wholeFile: wholeFile) + ["--src-prefix=a/", "--dst-prefix=b/"]
        switch source {
        case .commit(let commit):
            return GitCommand(["diff-tree", "-r", "-M", "--root", "--no-commit-id", "--diff-merges=first-parent"] + patch + [commit.hex], in: directory)
        case .commits(let from, let to, let group):
            guard group != .conflicted else { return nil }
            return GitCommand(["diff-tree", "-r", "-M"] + patch + [(from ?? format.emptyTree).hex, to.hex], in: directory)
        case .worktree(let path, .staged, let head):
            return GitCommand(["diff-index", "--cached", "-r", "-M"] + patch + [(head ?? format.emptyTree).hex], in: path)
        case .worktree(let path, .unstaged, _):
            return GitCommand(["diff-files", "-r", "-M"] + patch, in: path)
        case .worktree(_, .untracked, _), .worktree(_, .conflicted, _), .submodule:
            return nil
        }
    }

    /// Runs the command and hands over the files' patches, by their paths, as
    /// they come. The first go out as soon as git has printed them.
    @concurrent
    static func read(
        _ files: [DiffFile],
        with command: GitCommand,
        git: Git,
        limit: Int = limit,
        batchSize: Int = batchSize,
        found: ([String: FilePatch]) -> Void
    ) async throws {
        let paths = pathsByHeader(files)
        guard !paths.isEmpty else { return }
        var batch: [String: FilePatch] = [:]
        var batchBytes = 0
        var hasSent = false

        func take(_ section: ArraySlice<UInt8>) throws {
            let header = section.prefix { $0 != 0x0A }
            guard let path = paths[Array(header)] else { return }
            do {
                // A file that became another kind of file has two sections,
                // one after the other, as it has when it's read on its own.
                let bytes = (batch[path]?.bytes ?? []) + section
                batch[path] = try PatchParser.parse(bytes)
                batchBytes += section.count
            } catch {
                throw RepositoryError.unexpectedOutput(command, error.description)
            }
        }
        func send() {
            guard !batch.isEmpty else { return }
            found(batch)
            batch = [:]
            batchBytes = 0
            hasSent = true
        }

        var output: [UInt8] = []
        var read = 0
        for try await chunk in git.stream(command) {
            read += chunk.count
            // What has come so far is still good, and so is every whole file in it.
            guard read <= limit else { break }
            // A section that started in the last chunk ends where the next one
            // starts, which can be across the two.
            let searched = max(0, output.count - sectionStart.count)
            output.append(contentsOf: chunk)
            let starts = sectionStarts(in: output, from: searched)
            guard let last = starts.last else { continue }
            var start = 0
            for next in starts where next > start {
                try take(output[start..<next])
                start = next
            }
            output.removeSubrange(..<last)
            try Task.checkCancellation()
            // The last file of a batch can have a second section to come, so it
            // waits for the next.
            if !hasSent || batchBytes >= batchSize {
                let waiting = Array(output.prefix { $0 != 0x0A })
                let held = paths[waiting].flatMap { path in batch.removeValue(forKey: path).map { (path, $0) } }
                send()
                if let held { batch[held.0] = held.1 }
            }
        }
        try Task.checkCancellation()
        if read <= limit, output.starts(with: sectionStart) { try take(output[...]) }
        send()
    }

    /// The line that starts each file's section. A file whose name git would
    /// write in quotes, with a tab or a quote in it, isn't there, and neither
    /// are files whose lines would be the same.
    private static func pathsByHeader(_ files: [DiffFile]) -> [[UInt8]: String] {
        var paths: [[UInt8]: String] = [:]
        paths.reserveCapacity(files.count)
        var repeated: Set<[UInt8]> = []
        for file in files {
            let old = file.oldPath ?? file.path
            guard isWrittenAsIs(old), isWrittenAsIs(file.path) else { continue }
            let header = sectionStart + Array("a/\(old) b/\(file.path)".utf8)
            if paths.updateValue(file.path, forKey: header) != nil { repeated.insert(header) }
        }
        for header in repeated { paths[header] = nil }
        return paths
    }

    /// Whether git writes a path without quotes. By default it quotes one that
    /// isn't ASCII too.
    private static func isWrittenAsIs(_ path: String) -> Bool {
        path.utf8.allSatisfy { $0 >= 0x20 && $0 < 0x7F && $0 != UInt8(ascii: "\"") && $0 != UInt8(ascii: "\\") }
    }

    /// Where sections start. Every line of a hunk has a `+`, a `-`, a space or a
    /// backslash in front of it, so no line of a file can look like one.
    private static func sectionStarts(in output: [UInt8], from: Int) -> [Int] {
        output.withUnsafeBytes { bytes in
            sectionStart.withUnsafeBytes { wanted in
                var starts: [Int] = []
                var position = from
                while position < bytes.count, let found = memmem(bytes.baseAddress! + position, bytes.count - position, wanted.baseAddress!, wanted.count) {
                    let start = UnsafeRawPointer(found) - bytes.baseAddress!
                    if start == 0 || bytes[start - 1] == 0x0A { starts.append(start) }
                    position = start + wanted.count
                }
                return starts
            }
        }
    }
}

extension RepositorySession {
    /// Reads the patches of all the files of a commit, a comparison or one list
    /// of a worktree's changes, by the files' paths, a part at a time, so that
    /// the first can show while the rest are still coming.
    ///
    /// It can leave files out, and `patch(of:from:wholeFile:)` reads those:
    /// untracked and conflicted ones, which git has no one command for, the
    /// ones after the first 64 MB, and a few with unusual names.
    ///
    /// - Parameters:
    ///   - files: The files that `source` has, all of them.
    ///   - wholeFile: Whether the patches have every line of their files rather
    ///     than only their hunks (decision 74).
    public nonisolated func patches(of files: [DiffFile], from source: PatchSource, wholeFile: Bool = false) -> AsyncThrowingStream<[String: FilePatch], any Error> {
        AsyncThrowingStream { continuation in
            guard let command = PatchesLoader.command(for: source, wholeFile: wholeFile, format: location.format, directory: location.commonDirectory) else {
                return continuation.finish()
            }
            let task = Task { [git] in
                do {
                    try await PatchesLoader.read(files, with: command, git: git) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
