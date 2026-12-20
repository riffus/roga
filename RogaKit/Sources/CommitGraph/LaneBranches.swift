import GitCore

extension LaneLayout {
    /// The branches that give lines their colors (decision 199). A line takes
    /// its branch's color at the branch's newest commit, and keeps it until
    /// it reaches another branch's, so a branch's commits are one color from
    /// its newest down to where it left the branch it was made from.
    public struct Branches: Sendable {
        /// The newest commits of the default branch: here, on its upstream and
        /// on the remote. The line of first parents down from each is
        /// `mainColor`, and no other line is.
        public var main: [Position]
        /// The name of the branch whose newest commit each of these is, which
        /// picks the color its line starts from.
        public var names: [Position: String]

        public init(main: [Position] = [], names: [Position: String] = [:]) {
            self.main = main
            self.names = names
        }

        /// The branches among a repository's refs. A commit that's the newest
        /// of several goes by a branch here before a remote's, and then by the
        /// first name. A remote's branch goes by its name on the remote, so
        /// that it picks the color the branch here would.
        ///
        /// Which branch is checked out doesn't matter, because history stays
        /// as it is when a window goes from one worktree to another (decision
        /// 176).
        public init(_ refs: RefList, in graph: CommitGraph) {
            main = refs.mainBranchCommits.compactMap { graph.position(of: $0) }
            names = [:]
            for kind in [Ref.Kind.branch, .remoteBranch] {
                for ref in refs.refs where ref.kind == kind && ref.symbolicTarget == nil {
                    guard let position = graph.position(of: ref.peeled), names[position] == nil else { continue }
                    names[position] = Ref.nameOnItsRemote(ref.name) ?? ref.shortName
                }
            }
        }
    }

    /// The color of the default branch's line, which no other line has.
    public static let mainColor = 0

    /// The color a line in a column starts from when it isn't a branch's, as
    /// when the branch was deleted once it was merged: the column's own, in
    /// turn, leaving out `mainColor`.
    static func color(ofColumn column: Int) -> Int {
        1 + (column + colors - 2) % (colors - 1)
    }

    /// The color a branch's line starts from, which its name picks, so that it
    /// usually stays the same as other branches come and go. It's the FNV-1a
    /// hash of the name, because Swift's own differs from one launch to the
    /// next.
    static func color(ofBranch name: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in name.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return 1 + Int(hash % UInt32(colors - 1))
    }
}
