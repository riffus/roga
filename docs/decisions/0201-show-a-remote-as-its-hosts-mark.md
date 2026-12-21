# 201. Show a remote as its host's mark

Accepted on 2026-12-20. Partly supersedes [decision 200](0200-color-a-branch-by-its-line-and-put-clouds-in-ink.md), where each remote was a cloud, filled when a branch here tracks its branch and outlined when none does. Its ink and gray, its letters and everything it says about a branch's color still hold. [Decision 35](0035-one-cloud-for-each-remote-on-a-badge.md) and [decision 135](0135-one-row-for-each-branch-with-a-cloud-for-each-remote-that-has-it.md) have a mark wherever they say cloud, and what they say about which remotes are shown, and in what order, still holds.

## Context

Every remote was a cloud, which says only that a branch is somewhere else. Most people know GitHub's mark at a glance, and a mark can also say that a remote is a folder on a drive or a machine at home, which a cloud gets wrong. Since decision 200 the color belongs to the branch, so whatever stands for the remote is in ink, which is also how the hosts want their logos shown.

This is A on the boards in [docs/design/host-marks](../design/host-marks/README.md), which was picked along with decision 200's colors.

## Decision

**A remote is shown as the mark of what it's on,** on badges in history, in the refs card, and before its name in the row a narrow window has for the branch:

- GitHub and Bitbucket have their own marks.
- Any other site has a globe, GitLab and Azure DevOps included.
- A machine reached over SSH, such as a NAS, has a server.
- A folder on this Mac or on a drive has a folder.
- A remote whose address Roga can't read has a cloud, and so does one that has branches left but isn't configured any more.

**The URL alone decides.** A host counts as GitHub when it's `github.com` or under it, or ends in `.ghe.com`, or when its name starts with `github.`, as a company's own usually does. Someone with two accounts often gives each a name in ssh's configuration, such as `github.com-work` or `github-work`, and those count too. Bitbucket goes by the same rule. Over SSH, a site takes everyone as the user `git`, so an address with another user, a short name, a name that ends in `.local` or a number is a machine of someone's own.

**A mark is in ink when a branch here tracks the remote's branch, and gray when none does.** A logo can't be outlined as a cloud could, so color alone says it now. The gray is a little fainter than decision 200's to keep the two apart. On a filled badge the mark has the color of the text, faded when nothing here tracks the branch. An upstream that's gone is a dashed ring in the refs card, since there's nothing left on its host to show.

**GitLab and Azure DevOps have the globe.** GitLab's [trademark guidelines](https://handbook.gitlab.com/handbook/marketing/brand-experience/trademark-guidelines/) allow its logos only in copies of GitLab's own software, and say that requests to use them in other products' interfaces will generally be refused. Microsoft's [trademark guidelines](https://www.microsoft.com/en-us/legal/intellectualproperty/trademarks) say its logos and product icons can't be used without a license. So neither mark is in the app, and Roga doesn't tell their addresses apart from any other site's.

**The other two need clearing before a release.** The licenses of the drawings cover the files, and the marks themselves belong to GitHub and Atlassian:

- GitHub's [rules](https://brand.github.com/foundations/logo) allow its logo for showing an integration, in black or white and in a few cases gray, with no other changes. They also list using it without permission among the things not to do, so GitHub has to be asked.
- Atlassian's rules allow an app's logo only where the Atlassian context is clear, and keep its logos for third-party integrations to itself, so Atlassian has to be asked.

A host that says no gets the globe, which takes one line in `RemoteHostIcon.swift`.

## Consequences

- A glance says where a branch is, and a fork with a mirror on a drive shows two different marks.
- A branch that's on its remote but isn't tracked is told apart from a tracked one by how dark its mark is. Tooltips and VoiceOver say it in words, as before. Both colors are 3:1 at least on a row, on a selected one and on every filled badge, and tests check that.
- A company's GitHub Enterprise at an address that doesn't start with `github.` has the globe. `KeyHost` asks `gh` which hosts are GitHub's, which the marks don't do, because they'd have to wait for it to run.
- What the remotes are on is read from git's configuration beside the first history, so the first rows have their marks already. Each later load looks again, so a remote that moves to another host changes its mark.
- The icon script also takes SVGs that are filled rather than stroked, from `docs/design/icons/hosts`. Those have one weight, since a logo can't be made bolder.
- The sample in Settings has the globe, since it's a picture of no repository in particular.
- `LICENSE-octicons.txt` and `LICENSE-material-design-icons.txt` ship in the app beside Lucide's, and About names where the marks come from and says whose they are.

## Alternatives considered

- **Give the mark the branch's color.** GitHub's rules don't allow it, as decision 200 says.
- **Two versions of GitHub's cat to tell a fork from its upstream.** GitHub's rules don't allow changed versions of its logo, and git doesn't say which remote is the fork. The letters tell remotes apart on any host.
- **Outline a mark that nothing here tracks.** At 13 points an outlined cat can't be read, and it would be another changed logo.
- **Keep the cloud where the host isn't known to be a site.** A folder on a drive isn't in a cloud, and Lucide already has a server and a folder.
