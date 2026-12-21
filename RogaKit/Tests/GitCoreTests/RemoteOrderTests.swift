import Testing
@testable import GitCore

/// The order a repository's remotes come in, and the letters that tell them
/// apart (decision 200).
struct RemoteOrderTests {
    let commit = ObjectID(hex: "da9ff97390adfc8a4a4b4c0f0a1481c9084145d5")!

    @Test func originComesFirstAndTheRestFromAToZ() {
        let order = RemoteOrder(["upstream", "backup", "origin", "backup"])
        #expect(order.names == ["origin", "backup", "upstream"])
        #expect(order.slot(of: "origin") == 0)
        #expect(order.slot(of: "upstream") == 2)
        #expect(order.slot(of: "fork") == nil)
        // Without origin, the first from A to Z comes first.
        #expect(RemoteOrder(["upstream", "backup"]).names == ["backup", "upstream"])
    }

    @Test func aRemoteBranchIsOnTheLongestRemoteItsNameStartsWith() {
        let order = RemoteOrder(["origin", "team", "team/fork"])
        #expect(order.remote(ofRemoteBranch: "refs/remotes/origin/tm/fix") == "origin")
        #expect(order.remote(ofRemoteBranch: "refs/remotes/team/fork/fix") == "team/fork")
        #expect(order.remote(ofRemoteBranch: "refs/remotes/team/fix") == "team")
        #expect(order.slot(ofRemoteBranch: "refs/remotes/team/fork/fix") == 2)
        // A local branch isn't on a remote.
        #expect(order.remote(ofRemoteBranch: "refs/heads/origin/fix") == nil)
        #expect(order.slot(ofRemoteBranch: "refs/remotes/gone/fix") == nil)
    }

    /// A remote that was removed but has branches left is in the order too, as
    /// the refs card lists it.
    @Test func aRemoteWithBranchesLeftIsInTheOrder() {
        let refs = [
            Ref(name: "refs/heads/main", target: commit, upstream: "refs/remotes/origin/main"),
            Ref(name: "refs/remotes/origin/main", target: commit),
            Ref(name: "refs/remotes/old/main", target: commit),
            Ref(name: "refs/tags/v1", target: commit),
        ]
        let order = RemoteOrder(configured: ["origin", "fork"], refs: refs)
        #expect(order.names == ["origin", "fork", "old"])
        #expect(RemoteOrder(configured: [], refs: refs).names == ["origin", "old"])
    }

    /// Every remote but origin has its first letter, or as many as it takes to
    /// tell it from another that starts the same.
    @Test func aRemoteHasTheFewestLettersThatSayWhichItIs() {
        func letters(_ names: [String]) -> [String?] {
            names.map(RemoteOrder(names).letters(of:))
        }
        #expect(letters(["origin", "upstream"]) == [nil, "u"])
        // origin has none, so another remote's o is enough.
        #expect(letters(["origin", "ours"]) == [nil, "o"])
        #expect(letters(["origin", "backup", "build", "upstream"]) == [nil, "ba", "bu", "u"])
        // One whose whole name starts another's has all of it.
        #expect(letters(["team", "team-old"]) == ["team", "team-"])
        // The only remote has nothing to be told apart from.
        #expect(letters(["upstream"]) == [nil])
        #expect(RemoteOrder(["origin"]).letters(of: "gone") == nil)
    }

    /// Each remote's mark says what it's on. One whose address hasn't been read
    /// has none yet, and one that isn't configured any more has the mark of a
    /// remote Roga knows nothing about (decision 201).
    @Test func aMarkSaysWhatARemoteIsOn() {
        let hosts: [String: RemoteHost] = ["origin": .gitHub, "backup": .folder]
        let order = RemoteOrder(["origin", "backup", "gone"], hosts: hosts)
        #expect(order.mark(of: "origin") == RemoteMark(host: .gitHub))
        #expect(order.mark(of: "backup") == RemoteMark(host: .folder, letters: "b"))
        #expect(order.mark(of: "gone") == RemoteMark(host: .unknown, letters: "g"))
        #expect(RemoteOrder(["origin"]).mark(of: "origin") == RemoteMark(host: nil))
        // A remote that moves to another host changes its mark, so the views
        // that go by the order draw again.
        #expect(order != RemoteOrder(["origin", "backup", "gone"], hosts: ["origin": .bitbucket, "backup": .folder]))
        // With no remotes, there's nothing to draw again.
        #expect(RemoteOrder([String]()) == RemoteOrder([String](), hosts: [:]))
    }
}
