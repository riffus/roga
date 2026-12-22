import DiffUI
import GitCore
import IconUI
import Observation
import RepositoryEngine

/// What's been kept of each conflict in a worktree's files from the changes pane,
/// so that every answer can be changed (decisions 60 and 203). A file is kept as it
/// was first read, with all of its conflicts, and a card for each one. What's on
/// disk is always that file with what the cards keep, and when it isn't, because an
/// editor or an agent wrote to it meanwhile, the file on disk becomes the new
/// starting point.
///
/// This lasts until `HEAD` moves, as when the merge is committed, or until Roga
/// quits. It goes on after a file's last conflict has an answer and the file is
/// staged, so that its cards stay.
@Observable
final class ConflictResolution {
    /// One of the conflicts, by its file and its index there.
    struct Place: Hashable {
        var path: String
        var index: Int
    }

    /// What an agent said about a conflict that it has no lines for.
    struct Note: Equatable {
        var words: String
        var icon: Icon?
        /// Whether it couldn't answer, rather than that it can't tell.
        var isFailure: Bool
    }

    struct Progress: Equatable {
        /// The file as first read, or for a conflict about the whole file, its two
        /// versions.
        var original: ConflictedFile
        /// A card for each of its conflicts.
        var cards: [ConflictCard]
        var notes: [Int: Note] = [:]
        /// Whether what both sides started from has been looked up.
        var hasBases = false
        /// The two versions of a file that has no conflict markers, such as one that
        /// a side deleted.
        var versions: ConflictVersions?

        init(_ file: ConflictedFile) {
            original = file
            cards = file.conflicts.map { _ in ConflictCard() }
        }

        init(_ versions: ConflictVersions) {
            func parts(_ version: ConflictVersion) -> (text: [UInt8], note: String?) {
                switch version {
                case .deleted: ([], "This side deleted the file")
                case .text(let text): (text, nil)
                case .other(let what): ([], what)
                }
            }
            let ours = parts(versions.ours), theirs = parts(versions.theirs)
            var card = ConflictCard()
            card.isWholeFile = true
            card.oursNote = ours.note
            card.theirsNote = theirs.note
            original = .whole(ours: ours.text, theirs: theirs.text)
            cards = [card]
            self.versions = versions
            hasBases = true
        }

        /// What's in place of each conflict that has an answer.
        var choices: [Int: ConflictedFile.Choice] {
            Dictionary(uniqueKeysWithValues: cards.enumerated().compactMap { index, card in card.choice.map { (index, $0) } })
        }
        /// What the file has with these answers, which is what's on disk. It isn't
        /// for a conflict about the whole file, which git writes.
        var current: [UInt8] { original.resolving(choices) }
        /// How many conflicts are left.
        var left: Int { cards.count { !$0.isResolved } }
        /// The conflicts that an agent could still say something about.
        var unasked: [Int] {
            guard versions == nil else { return [] }
            return cards.indices.filter { !cards[$0].isResolved && cards[$0].suggestion == nil && notes[$0]?.isFailure ?? true }
        }
        /// The side whose version of the whole file is kept.
        var keptSide: ConflictSide? {
            guard versions != nil else { return nil }
            return switch cards.first?.kept {
            case .ours: .ours
            case .theirs: .theirs
            default: nil
            }
        }
    }

    private var files: [String: Progress] = [:]
    /// The conflicted files that have been read and have nothing left to choose, as
    /// after an editor or an agent wrote what they should be.
    private var settled: Set<String> = []
    /// The files that were conflicted and got staged here, which taking them back
    /// out of the index makes conflicted again.
    @ObservationIgnored private var staged: Set<String> = []
    /// The files that git is writing one side's version of, or the conflict back
    /// into, so what's on disk isn't what their card says yet.
    @ObservationIgnored private var beingWritten: [String: Int] = [:]
    /// The commit all of it is for.
    @ObservationIgnored private var head: ObjectID??
    /// How many times each file's answers have changed, so that a file that was
    /// being read meanwhile doesn't go over them.
    @ObservationIgnored private var changes: [String: Int] = [:]

    /// What's been kept in a file, as last read or written.
    func progress(of path: String) -> Progress? { files[path] }

    /// Whether every one of a file's conflicts has an answer from here.
    func isAnswered(_ path: String) -> Bool { files[path]?.left == 0 }

    /// The files whose conflicts all have an answer from here.
    var answered: Set<String> { Set(files.lazy.filter { $0.value.left == 0 }.map(\.key)) }

    /// Whether a conflicted file has nothing left to choose, so that it can be
    /// staged.
    func hasNothingLeft(in path: String) -> Bool { settled.contains(path) || isAnswered(path) }

    /// How many conflicts are left in a conflicted file. One that hasn't been read
    /// has at least one. One with nothing left to choose still has to be staged, so
    /// it counts too, but not where there's no index.
    func left(in path: String, hasIndex: Bool) -> Int {
        guard let progress = files[path] else { return !hasIndex && settled.contains(path) ? 0 : 1 }
        return hasIndex ? max(1, progress.left) : progress.left
    }

    /// Whether staging a file here is what made it no longer conflicted.
    func wasStagedHere(_ path: String) -> Bool { staged.contains(path) }

    func stagedHere(_ paths: [String]) { staged.formUnion(paths) }

    /// Says that git starts writing a file, or that it's done.
    func isWriting(_ path: String, _ isStarting: Bool) {
        let count = (beingWritten[path] ?? 0) + (isStarting ? 1 : -1)
        beingWritten[path] = count > 0 ? count : nil
    }

    func remember(_ progress: Progress, for path: String) {
        changes[path, default: 0] += 1
        files[path] = progress
    }

    /// Forgets a file, once something else took its place.
    func forget(_ path: String) {
        changes[path, default: 0] += 1
        files[path] = nil
        settled.remove(path)
    }

    /// Lets go of the files that a newer list says are no longer what they were.
    ///
    /// - Parameter isPartway: Whether the merge, rebase or other work that stopped
    ///   on the conflicts is still going, while which a file that ends up as it is
    ///   in `HEAD` isn't listed any more and can still have its answers changed.
    func follow(_ listed: WorktreeChanges, isPartway: Bool) {
        guard head == .some(listed.head) else {
            files = [:]
            settled = []
            staged = []
            head = .some(listed.head)
            return
        }
        let conflicted = Set(listed.conflicted.map(\.path)), inIndex = Set(listed.staged.map(\.path))
        let onDisk = Set(listed.unstaged.map(\.path) + listed.untracked.map(\.path))
        for (path, progress) in files where !conflicted.contains(path) {
            // One that was changed since it was staged isn't the cards' any more.
            if progress.left > 0 || onDisk.contains(path) || !(inIndex.contains(path) || isPartway) { forget(path) }
        }
        if !settled.isSubset(of: conflicted) { settled.formIntersection(conflicted) }
        if !isPartway { staged.formIntersection(inIndex) }
    }

    /// Reads a file's conflicts, and what's been kept of them if it's still what's
    /// on disk. It's nil when the file has nothing left to choose.
    ///
    /// - Parameters:
    ///   - needsBases: Whether to look up what both sides started from, for marking
    ///     what each changed.
    ///   - hasIndex: Whether git's index says what the conflicts are, which it
    ///     doesn't in a jj workspace.
    func read(_ path: String, in worktree: String, from session: RepositorySession, needsBases: Bool, hasIndex: Bool) async throws -> Progress? {
        let before = changes[path]
        let known = files[path]
        if let known, beingWritten[path] != nil { return known }
        let onDisk = try? await session.conflictedFile(path, in: worktree)
        try Task.checkCancellation()
        guard changes[path] == before, beingWritten[path] == nil else { return files[path] }

        var progress: Progress
        if let known, known.versions == nil, onDisk?.bytes == known.current {
            progress = known
        } else if let known, let kept = known.keptSide {
            // Its two versions aren't in the index any more.
            let isDeleted = (kept == .ours ? known.versions?.ours : known.versions?.theirs) == .deleted
            guard isDeleted == (onDisk == nil) || !hasBytes(known, kept) else {
                forget(path)
                return nil
            }
            return known
        } else if let onDisk, onDisk.hasConflicts {
            progress = Progress(onDisk)
        } else {
            let versions = hasIndex ? try await session.conflictVersions(of: path, in: worktree) : nil
            try Task.checkCancellation()
            guard changes[path] == before else { return files[path] }
            guard let versions else {
                files[path] = nil
                settled.insert(path)
                return nil
            }
            progress = known?.versions == versions ? known! : Progress(versions)
        }
        if needsBases, !progress.hasBases {
            let bases = hasIndex ? (try? await session.conflictBases(of: progress.original, at: path, in: worktree)) : progress.original.bases(from: nil)
            try Task.checkCancellation()
            guard changes[path] == before else { return files[path] }
            for (index, base) in bases ?? [:] where progress.cards.indices.contains(index) { progress.cards[index].base = base }
            progress.hasBases = true
        }
        settled.remove(path)
        if files[path] != progress { files[path] = progress }
        return progress
    }

    /// Whether a side's version is a file whose bytes can be read.
    private func hasBytes(_ progress: Progress, _ side: ConflictSide) -> Bool {
        if case .other = side == .ours ? progress.versions?.ours : progress.versions?.theirs { false } else { true }
    }
}

/// How far a conflicted file showing in the changes pane has got, for its row.
struct ConflictSummary: Equatable {
    /// How many conflicts it had when first read, or 0 for a file with nothing left
    /// to choose.
    var total: Int
    /// How many are left.
    var left: Int
    /// What the sides are called.
    var sides: ConflictSides
}
