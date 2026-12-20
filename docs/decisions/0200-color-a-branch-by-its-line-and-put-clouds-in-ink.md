# 200. Color a branch by its line, and put clouds in ink

Accepted on 2026-12-20. Partly supersedes [decision 134](0134-color-a-branch-by-the-remote-its-upstream-is-on.md), which colored a branch and its clouds by remote. What its clouds say by being filled or outlined, the filled name in the refs card, and a remote's branch being gray all still hold. [Decision 201](0201-show-a-remote-as-its-hosts-mark.md) puts the mark of each remote's host in place of its cloud, so only ink and gray say whether a branch here tracks the remote's, and no longer a fill and an outline.

## Context

A branch took the color of the remote its upstream is on. Most repositories have one remote, so nearly every badge in them was sky, and so was the ring around the commit `HEAD` is on, whatever color the lines beside them were. Color said the one thing that was the same everywhere, and nothing showed which line a badge belonged to.

Since [decision 199](0199-color-the-graphs-lines-by-branch.md), a line's color is its branch's, so the badge can have it too. The options are on the boards in [docs/design/host-marks](../design/host-marks/README.md), and A was picked: the badge takes its line's color, and what stands for the remote is in ink.

## Decision

**A branch has the color of its line at its newest commit, wherever it shows.** That's its badge in history, the ring around its commit while it's checked out, its icon in the refs card, where a worktree's row and the checkout's row at the bottom have it too, and its icon in the title row. The badge and the name of the branch checked out here are filled with it. So the default branch is always pink. Two branches on one commit are on one line, so they have one color.

**A branch that no remote has is a faint version of its color.** The edge of its badge is 45% as strong, and its name and icon are a little faded. While it's checked out here, its badge and its name in the refs card have a pale fill with the name in color, in place of a solid fill with white text. The ring stays as strong as the line it's on. A branch is faint when it tracks no remote's branch that exists and no remote has a branch of its name, so one whose upstream was deleted after a merge is faint again. In a repository where no remote has any branch, none are faint, since it would say nothing.

**Gray is left for what isn't a branch here:** a remote's branch, a tag, a detached `HEAD` and a jj workspace. A branch is also gray for the moment until history has loaded as far as its newest commit.

**A cloud is in ink, or in gray when nothing here tracks that remote's branch.** It's still filled in the first case and outlined in the second, and on a filled badge it takes the color of the text.

**A remote other than `origin` has its first letter after its cloud,** or a few when another remote starts with the same one, as `ba` and `bu` for `backup` and `build`. `origin` has none, and neither does a repository's only remote. That's on badges and in the refs card. The title row names the remote after its cloud already. No badge names its remote in full any more, as `tm/fix | origin` did when there were more remotes than colors.

## Consequences

- A badge, its dot and its line are one color, so a branch can be followed from its name down.
- Remotes no longer depend on telling two hues apart, and there can be any number of them.
- A branch that was never pushed is told apart by its missing cloud as well as by how faint it is.
- A remote's copy of a branch is gray on a colored line, so only the dot beside it ties the two together.
- With seven colors besides pink, two branches that aren't beside each other can have the same one.
- A branch's color can change when a branch beside it comes or goes, as its line's does.
- `BranchTint` says which color a branch takes and whether it's faint. `RepositoryModel` works it out from the lanes and the refs for every view, so they can't disagree.
- Each of the eight colors has a darker or lighter shade for names and for fills where the line's own doesn't read. A name is 4.5:1 at least on its badge and on its fill, faint ones included, because a name fades only as far as that allows. Lines, rings and clouds are 3:1 on a row and on a selected one. A faint icon is 3:1 on a row, but can be under that on a selected one, where the branch's name is beside it. Tests check each of these in both themes and appearances.

## Alternatives considered

- **Color the cloud or the host's mark too.** It ties a remote's copy to its line, but GitHub's rules don't allow its mark in another color, so some remotes' marks would have the branch's color and others wouldn't.
- **Keep gray for a branch that isn't pushed,** which is how a remote's copy and a tag look, though it's the branch that's only here.
- **A pale fill or a dashed edge for a branch that isn't pushed.** The first looked like the branch checked out here, and a dashed edge already means a merge base.
- **The remote's whole name after its cloud,** which takes about 50 points on every badge that has it.
