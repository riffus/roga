import GitCore
import Testing

/// What a remote is on, from its URL (decision 201).
struct RemoteHostTests {
    @Test(arguments: [
        // However the URL gets there.
        ("https://github.com/acme/tides.git", RemoteHost.gitHub),
        ("https://sam:token@github.com/acme/tides.git", .gitHub),
        ("git@github.com:acme/tides.git", .gitHub),
        ("ssh://git@ssh.github.com:443/acme/tides.git", .gitHub),
        ("https://GitHub.com/acme/tides", .gitHub),
        ("git@bitbucket.org:acme/tides.git", .bitbucket),
        // A company's own.
        ("https://github.example.com/acme/tides.git", .gitHub),
        ("https://acme.ghe.com/acme/tides.git", .gitHub),
        ("ssh://git@bitbucket.example.com:7999/acme/tides.git", .bitbucket),
        // A second account, by a name from ssh's configuration.
        ("git@github.com-work:acme/tides.git", .gitHub),
        ("git@github-work:acme/tides.git", .gitHub),
        // Other sites, GitLab's included.
        ("https://codeberg.org/acme/tides.git", .web),
        ("git@gitlab.com:acme/tides.git", .web),
        ("ssh://git@altssh.gitlab.com:443/acme/tides.git", .web),
        ("git@gitlab.example.com:acme/tides.git", .web),
        ("git@codeberg.org:acme/tides.git", .web),
        ("git@ssh.dev.azure.com:v3/acme/tides/tides", .web),
        ("https://github-mirror.example.com/tides.git", .web),
        ("https://notgithub.com/tides.git", .web),
        ("http://nas:3000/acme/tides.git", .web),
        ("git://git.example.org/tides.git", .web),
        // Machines of someone's own.
        ("sam@box.example.com:tides.git", .server),
        ("nas:/volume1/git/tides.git", .server),
        ("git@gitserver:tides.git", .server),
        ("git@nas.local:tides.git", .server),
        ("ssh://git@192.168.1.20/srv/tides.git", .server),
        ("ssh://git@[fe80::1]/srv/tides.git", .server),
        ("ssh://box.example.com/srv/tides.git", .server),
        // Folders.
        ("/Volumes/Backup/tides.git", .folder),
        ("../tides.git", .folder),
        ("./a:b/tides.git", .folder),
        ("file:///Volumes/Backup/tides.git", .folder),
        // Nothing Roga can read.
        ("codecommit::us-east-1://tides", .unknown),
        ("ext::sleep 30", .unknown),
        ("", .unknown),
    ])
    func saysWhatARemoteIsOn(url: String, host: RemoteHost) {
        #expect(RemoteHost(url: url) == host)
    }
}
