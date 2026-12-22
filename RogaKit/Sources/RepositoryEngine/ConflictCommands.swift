import Foundation
import GitCore
import GitRunner

/// One of the two sides of a conflict, as git names them.
public enum ConflictSide: Sendable, Hashable {
    /// `HEAD`'s side, which in a rebase is what the commits are going onto.
    case ours
    /// The side coming in: the branch being merged, the commit being replayed,
    /// a revert's undoing or the stash.
    case theirs

    /// What `git checkout` calls it.
    var flag: String {
        switch self {
        case .ours: "--ours"
        case .theirs: "--theirs"
        }
    }
}

/// A conflicted file changed on disk after Roga read it, such as when an editor or
/// an agent wrote to it, so Roga didn't write over it.
public struct ConflictedFileChanged: Error, Sendable, Hashable, CustomStringConvertible {
    public var path: String

    public var description: String {
        "\(path) changed on disk after it was read, so nothing was written to it. It now shows its latest contents."
    }
}

/// What one side has of a file that git couldn't write conflict markers in.
public enum ConflictVersion: Sendable, Hashable {
    /// The side deleted it, or never had it.
    case deleted
    /// Its text.
    case text([UInt8])
    /// Something that can't be shown as lines, by what it is, such as
    /// `Binary file`.
    case other(String)
}

/// The two versions of a file with a conflict that isn't between markers, such as
/// one that a side deleted or a picture that both changed.
public struct ConflictVersions: Sendable, Hashable {
    public var ours: ConflictVersion
    public var theirs: ConflictVersion

    public init(ours: ConflictVersion, theirs: ConflictVersion) {
        self.ours = ours
        self.theirs = theirs
    }
}

/// Reading the conflicts in a worktree's file and writing what resolves them
/// (decision 60). The conflicts are in the file itself, so it's read and written
/// directly, and git only comes in to keep one side's whole version or to mark a
/// file resolved.
enum ConflictCommands {
    /// The largest file Roga reads for its conflicts. Bigger ones show as a patch.
    static let fileLimit = 16 << 20

    /// Reads a file in a worktree and finds its conflicts. It's nil when the path
    /// isn't a regular file, such as a link or a folder, or is too big.
    static func read(_ path: String, in worktree: String) throws -> ConflictedFile? {
        let fullPath = (worktree as NSString).appendingPathComponent(path)
        let attributes = try FileManager.default.attributesOfItem(atPath: fullPath)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              (attributes[.size] as? Int ?? 0) <= fileLimit,
              let data = FileManager.default.contents(atPath: fullPath)
        else { return nil }
        return ConflictedFile.parse(Array(data))
    }

    /// Writes a file's new contents in place, so that it keeps its permissions,
    /// as long as it still has exactly what Roga read.
    ///
    /// - Throws: `ConflictedFileChanged` when it doesn't, which writes nothing.
    static func write(_ bytes: [UInt8], replacing expected: [UInt8], at path: String, in worktree: String) throws {
        let url = URL(fileURLWithPath: (worktree as NSString).appendingPathComponent(path))
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let current = try handle.readToEnd() ?? Data()
        guard current.elementsEqual(expected) else { throw ConflictedFileChanged(path: path) }
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: bytes)
        try handle.truncate(atOffset: UInt64(bytes.count))
    }

    /// What both sides of each conflict in a file started from, by the conflict's
    /// index, from the versions the index keeps until the file is staged. git
    /// merges those again and prints what it gets, and the file stays as it is.
    ///
    /// It's empty when the two sides didn't start from anything, as when both
    /// added the file.
    static func bases(of file: ConflictedFile, at path: String, in worktree: String, git: Git) async throws -> [Int: [UInt8]] {
        guard file.conflicts.contains(where: { $0.base == nil }) else { return file.bases(from: nil) }
        let stages = try await stages(of: path, in: worktree, git: git)
        guard let base = stages[1], let ours = stages[2], let theirs = stages[3] else { return file.bases(from: nil) }
        var command = GitCommand("merge-file", "--stdout", "--diff3", "--object-id", ours.id, base.id, theirs.id, in: worktree)
        // Its exit status is how many conflicts there are, up to 127.
        command.successStatuses = Set(0...127)
        return file.bases(from: ConflictedFile.parse(try await git.run(command).output))
    }

    /// The versions of a conflicted file that the index keeps, by their stage: 1
    /// is what both sides started from, 2 is ours and 3 is theirs.
    private static func stages(of path: String, in worktree: String, git: Git) async throws -> [Int: (mode: String, id: String)] {
        var command = GitCommand("ls-files", "--unmerged", "-z", "--", path, in: worktree)
        command.environment["GIT_LITERAL_PATHSPECS"] = "1"
        var stages: [Int: (mode: String, id: String)] = [:]
        // Each is `mode id stage`, a tab, then the path.
        for entry in try await git.run(command).output.split(separator: 0) {
            let parts = entry.prefix { $0 != 0x09 }.split(separator: 0x20).map { String(decoding: $0, as: UTF8.self) }
            guard parts.count == 3, let stage = Int(parts[2]), entry.dropFirst(entry.prefix { $0 != 0x09 }.count + 1).elementsEqual(path.utf8) else { continue }
            stages[stage] = (parts[0], parts[1])
        }
        return stages
    }

    /// The two versions of a conflicted file that has no conflict markers in it.
    /// It's nil when there's nothing left to choose, as after someone wrote what
    /// the file should be: a text file that both sides have, or one that's
    /// neither side's version.
    static func versions(of path: String, in worktree: String, git: Git) async throws -> ConflictVersions? {
        let stages = try await stages(of: path, in: worktree, git: git)
        guard stages[2] != nil || stages[3] != nil else { return nil }
        async let ours = version(stages[2], in: worktree, git: git)
        async let theirs = version(stages[3], in: worktree, git: git)
        let versions = ConflictVersions(ours: try await ours, theirs: try await theirs)
        if case .text = versions.ours, case .text = versions.theirs { return nil }
        let sides = [stages[2], stages[3]].compactMap(\.self)
        // A link or a submodule isn't a file to hash.
        guard sides.allSatisfy({ $0.mode.hasPrefix("100") }) else { return versions }
        let onDisk = try? await git.text(GitCommand("hash-object", "--", path, in: worktree))
        return onDisk == nil || sides.contains { $0.id == onDisk } ? versions : nil
    }

    private static func version(_ stage: (mode: String, id: String)?, in worktree: String, git: Git) async throws -> ConflictVersion {
        guard let stage else { return .deleted }
        switch stage.mode {
        case "120000": return .other("Symbolic link to " + (try await git.text(GitCommand("cat-file", "blob", stage.id, in: worktree))))
        case "160000": return .other("Submodule at " + stage.id.prefix(7))
        default: break
        }
        let size = Int(try await git.text(GitCommand("cat-file", "-s", stage.id, in: worktree))) ?? .max
        guard size <= fileLimit else { return .other("Too big to show here") }
        let bytes = try await git.run(GitCommand("cat-file", "blob", stage.id, in: worktree)).output
        // git calls a file binary when there's a zero byte near its start.
        return bytes.prefix(8000).contains(0) ? .other("Binary file") : .text(bytes)
    }

    /// Takes one side's whole version of each file, and marks them resolved. A
    /// file that side deleted goes.
    static func keep(_ side: ConflictSide, of paths: [String], in worktree: String, git: Git) async throws {
        var kept: [String] = []
        var deleted: [String] = []
        for path in paths {
            let stages = try await stages(of: path, in: worktree, git: git)
            let isDeleted = !stages.isEmpty && stages[side == .ours ? 2 : 3] == nil
            if isDeleted { deleted.append(path) } else { kept.append(path) }
        }
        if !deleted.isEmpty {
            try await IndexCommands.run(["rm", "--quiet", "--force", "--pathspec-from-file=-", "--pathspec-file-nul"], paths: deleted, in: worktree, git: git)
        }
        guard !kept.isEmpty else { return }
        try await checkOut(side, of: kept, in: worktree, git: git)
        try await IndexCommands.stage(kept, in: worktree, git: git)
    }

    private static func checkOut(_ side: ConflictSide, of paths: [String], in worktree: String, git: Git) async throws {
        try await IndexCommands.run(["checkout", side.flag, "--pathspec-from-file=-", "--pathspec-file-nul"], paths: paths, in: worktree, git: git)
    }

    /// Takes files that were staged after their conflicts were resolved back out,
    /// so that git counts them as conflicted again. What's on disk stays as it is.
    ///
    /// The paths go in the arguments, after which `git update-index` takes
    /// everything as a path, even one that starts with a dash.
    static func unresolve(_ paths: [String], in worktree: String, git: Git) async throws {
        guard !paths.isEmpty else { return }
        try await IndexCommands.run(["update-index", "--unresolve"] + paths, paths: nil, in: worktree, git: git)
    }

    /// Writes each file's conflicts back as git first wrote them, which throws away
    /// whatever resolved them. A file that one side deleted has no markers to write,
    /// so it gets the other side's version, as git left it.
    static func putBack(_ paths: [String], in worktree: String, git: Git) async throws {
        var merged: [String] = []
        for path in paths {
            var stages = try await stages(of: path, in: worktree, git: git)
            if stages.isEmpty {
                try await unresolve([path], in: worktree, git: git)
                stages = try await Self.stages(of: path, in: worktree, git: git)
            }
            switch (stages[2], stages[3]) {
            case (.some, nil): try await checkOut(.ours, of: [path], in: worktree, git: git)
            case (nil, .some): try await checkOut(.theirs, of: [path], in: worktree, git: git)
            default: merged.append(path)
            }
        }
        guard !merged.isEmpty else { return }
        try await IndexCommands.run(["checkout", "--merge", "--pathspec-from-file=-", "--pathspec-file-nul"], paths: merged, in: worktree, git: git)
    }

    /// What git would write after the markers on the side coming in, for naming the
    /// sides of a conflicted file that has no markers, such as a binary file or one
    /// that one side deleted. It's the commit being merged, replayed or picked, by
    /// its full hash, or `parent of` it for a revert, or `Stashed changes` when
    /// nothing is underway, which is what a stash pop leaves.
    static func incomingLabel(in worktree: String, git: Git) async throws -> String {
        let names = ["MERGE_HEAD", "REBASE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD"]
        let command = GitCommand(["rev-parse", "--path-format=absolute"] + names.flatMap { ["--git-path", $0] }, in: worktree)
        let paths = try await git.text(command).split(separator: "\n").map(String.init)
        for (name, path) in zip(names, paths) {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8),
                  let line = text.split(whereSeparator: \.isNewline).first,
                  let id = ObjectID(hex: line.trimmingCharacters(in: .whitespaces))
            else { continue }
            return name == "REVERT_HEAD" ? "parent of " + id.hex : id.hex
        }
        return "Stashed changes"
    }

    /// The commit a rebase that stopped is putting commits onto, which names the
    /// side git calls ours. It's nil when no rebase is underway.
    static func rebaseOnto(in worktree: String, git: Git) async throws -> ObjectID? {
        let path = try await git.text(GitCommand("rev-parse", "--path-format=absolute", "--git-path", "rebase-merge/onto", in: worktree))
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return ObjectID(hex: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
