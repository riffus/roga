/// The order a repository's remotes come in wherever a branch has a mark for
/// each, what each one's mark is (decision 201), and the letters that say which
/// remote it is (decision 200). origin comes first, because it's the remote a
/// clone starts with and the one most branches track, and the rest follow from A
/// to Z. History, the refs card and the title row all go by the same order.
public struct RemoteOrder: Sendable, Hashable {
    /// The remotes' names, in order.
    public let names: [String]
    /// The remotes' names from the longest to the shortest, for finding which
    /// remote a remote branch is on.
    private let longestFirst: [String]
    private let slots: [String: Int]
    private let letters: [String: String]
    /// What each remote is on, or nil while that hasn't been read.
    private let hosts: [String: RemoteHost]?

    /// - Parameters:
    ///   - names: The remotes' names, in any order.
    ///   - hosts: What each remote is on, by its name, or nil while their
    ///     addresses haven't been read.
    public init(_ names: some Sequence<String>, hosts: [String: RemoteHost]? = nil) {
        let unique = Set(names)
        // With no remotes there's nothing to mark, so reading their addresses
        // leaves the order as it was, and no view draws again for it.
        self.hosts = unique.isEmpty ? nil : hosts
        self.names = unique.sorted { first, second in
            if (first == "origin") != (second == "origin") { return first == "origin" }
            return first < second
        }
        longestFirst = self.names.sorted { $0.count > $1.count }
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
    ///   - hosts: What each remote is on, by its name, or nil while their
    ///     addresses haven't been read.
    ///   - refs: Every ref, whose remote branches can name a remote that isn't
    ///     configured any more.
    public init(configured: [String], hosts: [String: RemoteHost]? = nil, refs: [Ref]) {
        let longest = configured.sorted { $0.count > $1.count }
        let leftover = refs.lazy
            .filter { $0.kind == .remoteBranch }
            .map { RemoteDetails.remoteName(of: $0.shortName, amongLongestFirst: longest) }
        self.init(configured + leftover, hosts: hosts)
    }

    /// What stands for a remote beside a branch's name.
    public func mark(of remote: String) -> RemoteMark {
        RemoteMark(host: hosts.map { $0[remote] ?? .unknown }, letters: letters(of: remote))
    }

    /// What follows a remote's mark to say which remote it is: its first
    /// letter, or a few when another remote starts with the same one. Nil for
    /// origin, and for a repository's only remote, whose marks are bare.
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
