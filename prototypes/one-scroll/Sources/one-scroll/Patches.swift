import Foundation
import GitCore

/// One file of a diff, with everything that says how tall it is before any of
/// its text is built.
nonisolated struct ChangedFile: Sendable {
    var path: String
    var letter: Character
    var added: Int
    var removed: Int
    var patch: FilePatch
    /// How many rows the diff view gives the patch: one a line, and one more for
    /// each hunk, whose header takes two.
    var rows: Int

    init(section: [UInt8]) throws {
        patch = try PatchParser.parse(section)
        var added = 0, removed = 0, hunks = 0
        for line in patch.lines {
            switch line.kind {
            case .added: added += 1
            case .removed: removed += 1
            case .hunkHeader: hunks += 1
            case .context, .noNewline: break
            }
        }
        self.added = added
        self.removed = removed
        rows = patch.lines.count + hunks
        (path, letter) = Self.describe(section)
    }

    private static func describe(_ section: [UInt8]) -> (String, Character) {
        var letter: Character = "M"
        var old = "", new = "", renamed = ""
        var first = ""
        for line in section.prefix(4096).split(separator: 0x0A, omittingEmptySubsequences: false) {
            if line.starts(with: "@@".utf8) || line.starts(with: "Binary".utf8) { break }
            let text = String(decoding: line, as: UTF8.self)
            if text.hasPrefix("diff --git ") { first = text }
            if text.hasPrefix("new file") { letter = "A" }
            if text.hasPrefix("deleted file") { letter = "D" }
            if text.hasPrefix("rename to ") { letter = "R"; renamed = String(text.dropFirst(10)) }
            if text.hasPrefix("--- a/") { old = String(text.dropFirst(6)) }
            if text.hasPrefix("+++ b/") { new = String(text.dropFirst(6)) }
        }
        // `diff --git a/x b/x` is all there is for a binary file or a change of mode.
        let same = first.dropFirst(13)
        let path = [renamed, new, old].first { !$0.isEmpty } ?? String(same.prefix(max(0, (same.count - 3) / 2)))
        return (path, letter)
    }
}

/// Cuts what `git diff` prints into one section a file, as it arrives. A line of
/// a hunk starts with a space, a plus, a minus or a backslash, so a line that
/// starts with `diff --git ` is always the next file.
nonisolated struct PatchSplitter {
    private static let start = Array("\ndiff --git ".utf8)
    private var buffer: [UInt8] = []
    private var searched = 0

    mutating func add(_ chunk: Data) -> [[UInt8]] {
        buffer.append(contentsOf: chunk)
        var sections: [[UInt8]] = []
        var from = 0
        buffer.withUnsafeBufferPointer { bytes in
            guard let base = bytes.baseAddress else { return }
            while searched + Self.start.count <= bytes.count {
                guard let found = memchr(base + searched, 0x0A, bytes.count - searched) else { searched = bytes.count; break }
                let at = UnsafePointer(found.assumingMemoryBound(to: UInt8.self)) - base
                guard at + Self.start.count <= bytes.count else { searched = at; break }
                if memcmp(base + at, Self.start, Self.start.count) == 0 {
                    sections.append(Array(bytes[from...at]))
                    from = at + 1
                }
                searched = at + 1
            }
        }
        buffer.removeFirst(from)
        searched -= from
        return sections
    }

    func rest() -> [UInt8] { buffer }
}

nonisolated enum Patches {
    /// Every file's patch, in the batches they came in, from one `git diff`.
    static func load(repository: String, from: String, to: String) -> AsyncThrowingStream<[ChangedFile], Error> {
        AsyncThrowingStream { continuation in
            Thread.detachNewThread {
                do {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                    process.arguments = ["-C", repository, "diff", "-M"] + PatchParser.arguments + [from, to]
                    let pipe = Pipe()
                    process.standardOutput = pipe
                    try process.run()
                    var splitter = PatchSplitter()
                    while let chunk = try pipe.fileHandleForReading.read(upToCount: 1 << 18), !chunk.isEmpty {
                        let files = try splitter.add(chunk).map(ChangedFile.init)
                        if !files.isEmpty { continuation.yield(files) }
                    }
                    let last = splitter.rest()
                    if !last.isEmpty { continuation.yield([try ChangedFile(section: last)]) }
                    process.waitUntilExit()
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}
