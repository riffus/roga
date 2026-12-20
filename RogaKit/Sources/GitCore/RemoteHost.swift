/// What a remote is on, which says what its mark is wherever a branch has one
/// for each remote (decision 201).
public enum RemoteHost: Sendable, Hashable {
    case gitHub
    case gitLab
    case bitbucket
    /// Any other site.
    case web
    /// A machine someone reaches over SSH, such as a NAS.
    case server
    /// A folder on this Mac or on a drive.
    case folder
    /// An address Roga can't read, or a remote that has branches left but isn't
    /// configured any more.
    case unknown

    /// What's at a remote's URL, from the URL alone.
    ///
    /// GitHub, GitLab and Bitbucket can run on a company's own address, which
    /// usually starts with their name, as in `gitlab.example.com`. Someone with
    /// two accounts on one of them often gives each a name in ssh's
    /// configuration, such as `github.com-work` or `github-work`, so those
    /// count too.
    public init(url: String) {
        guard !url.isEmpty, !Self.namesHelper(url) else {
            self = .unknown
            return
        }
        guard let host = RemoteAddress.host(url) else {
            self = .folder
            return
        }
        self = if Self.isOn("github", at: "github.com", host) || host.hasSuffix(".ghe.com") {
            .gitHub
        } else if Self.isOn("gitlab", at: "gitlab.com", host) {
            .gitLab
        } else if Self.isOn("bitbucket", at: "bitbucket.org", host) {
            .bitbucket
        } else if Self.isServer(host, url: url) {
            .server
        } else {
            .web
        }
    }

    /// Whether the URL names a program that git hands it to, as in
    /// `codecommit::us-east-1://tides`, whose rest only that program can read.
    private static func namesHelper(_ url: String) -> Bool {
        guard let colons = url.firstRange(of: "::") else { return false }
        return url[..<colons.lowerBound].allSatisfy { $0.isLetter || $0.isNumber || "+-.".contains($0) }
    }

    private static func isOn(_ name: String, at site: String, _ host: String) -> Bool {
        host == site || host.hasSuffix("." + site) || host.hasPrefix(name + ".") || host.hasPrefix(name + "-") && !host.contains(".")
    }

    /// Whether it's a machine of someone's own rather than a site. Sites take
    /// everyone over SSH as the user `git`, as in `git@codeberg.org:a/b.git`,
    /// and a machine on the same network has a short name, one that ends in
    /// `.local`, or a number.
    private static func isServer(_ host: String, url: String) -> Bool {
        let user: Substring
        if let scheme = url.firstRange(of: "://") {
            guard url[..<scheme.lowerBound].lowercased().contains("ssh") else { return false }
            let rest = url[scheme.upperBound...]
            user = self.user(in: rest.prefix { $0 != "/" })
        } else {
            user = self.user(in: url.prefix { $0 != ":" })
        }
        return user != "git" || !host.contains(".") || host.hasSuffix(".local") || host.allSatisfy { $0.isNumber || $0 == "." }
    }

    private static func user(in authority: Substring) -> Substring {
        guard let at = authority.lastIndex(of: "@") else { return "" }
        return authority[..<at].prefix { $0 != ":" }
    }
}

/// What stands for a remote beside a branch's name (decision 201).
public struct RemoteMark: Sendable, Hashable {
    /// What the remote is on, or nil while its address hasn't been read, when
    /// its mark has room but isn't drawn.
    public var host: RemoteHost?
    /// What says which remote it is, after its mark, or nil for one that needs
    /// nothing to.
    public var letters: String?

    public init(host: RemoteHost?, letters: String? = nil) {
        self.host = host
        self.letters = letters
    }
}
