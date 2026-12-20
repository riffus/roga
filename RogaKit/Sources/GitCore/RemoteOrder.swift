/// The order a repository's remotes come in wherever a branch has a cloud for
/// each, and the letters that tell their clouds apart (decision 200). origin
/// comes first, because it's the remote a clone starts with and the one most
/// branches track, and the rest follow from A to Z. History, the refs card and
/// the title row all go by the same order.
public struct RemoteOrder: Sendable, Hashable {
    /// The remotes' names, in order.
    public let names: [String]
    /// The remotes' names from the longest to the shortest, for finding which
    /// remote a remote branch is on.
    private let longestFirst: [String]
    private let slots: [String: Int]
    private let letters: [String: String]

    public init(_ names: some Sequence<String>) {
        let unique = Set(names)
        self.names = unique.sorted { first, second in
            if (first == "origin") != (second == "origin") { return first == "origin" }
            return first < second
        }
        longestFirst = unique.sorted { $0.count > $1.count }
        slots = Dictionary(uniqueKeysWithValues: self.names.enumerated().map { ($1, $0) })
        letters = unique.count > 1 ? Self.letters(of: unique.subtracting(["origin"]).sorted()) : [:]
    }

    /// The fewest letters each name starts with that no other does, from names
    /// in order, where the ones that share the most letters are side by side.
    private static func letters(of names: [String]) -> [String: String] {
        var letters: [String: String] = [:]
        for (index, name) in names.enumerated() {
            let neighbors = [index - 1, index + 1].filter(names.indices.contains)
            let shared = neighbors.map { zip(name, names[$0]).prefix { $0 == $1 }.count }.max() ?? 0
            letters[name] = String(name.prefix(shared + 1))
        }
        return letters
    }

    /// The remotes named by the configuration, and any that only have branches
    /// left from before they were removed, as the refs card lists them.
    ///
    /// - Parameters:
    ///   - configured: The names of the configured remotes.
    ///   - refs: Every ref, whose remote branches can name a remote that isn't
    ///     configured any more.
    public init(configured: [String], refs: [Ref]) {
        let longest = configured.sorted { $0.count > $1.count }
        let leftover = refs.lazy
            .filter { $0.kind == .remoteBranch }
            .map { RemoteDetails.remoteName(of: $0.shortName, amongLongestFirst: longest) }
        self.init(configured + leftover)
    }

    /// What follows a remote's cloud to say which remote it is: its first
    /// letter, or a few when another remote starts with the same one. Nil for
    /// origin, and for a repository's only remote, whose clouds are bare.
    public func letters(of remote: String) -> String? {
        letters[remote]
    }

    /// Where a remote comes in the order, or nil for a remote that isn't one of
    /// these.
    public func slot(of remote: String) -> Int? {
        slots[remote]
    }

    /// The remote a remote branch is on, by the branch's full name, such as
    /// `origin` for `refs/remotes/origin/tm/fix`. A remote's name can have
    /// slashes in it, so the longest one that fits wins, as in the refs card.
    public func remote(ofRemoteBranch name: String) -> String? {
        guard name.hasPrefix(Ref.remoteBranchPrefix) else { return nil }
        return RemoteDetails.remoteName(of: Ref.shortName(name), amongLongestFirst: longestFirst)
    }

    /// Where the remote a remote branch is on comes in the order, by the
    /// branch's full name.
    public func slot(ofRemoteBranch name: String) -> Int? {
        remote(ofRemoteBranch: name).flatMap(slot(of:))
    }
}
