# 199. Color the graph's lines by branch, and the default branch always pink

Accepted on 2026-12-20. Partly supersedes [decision 42](0042-run-each-line-down-to-its-parent-in-its-lanes-color.md): a line still runs down its own column to its parent in one color, but the color is its branch's rather than its column's.

## Context

A lane took its column's color when it started, so a line's color said where it was drawn and nothing about which branch it was. A branch made from `main` and not merged yet went on up `main`'s column, so the two were one pink line with nothing to show where the branch began. `main` itself was pink when its line started in the first column, and sky when a newer commit on another branch took that column.

Every branch on one remote has the same color on its badge ([decision 134](0134-color-a-branch-by-the-remote-its-upstream-is-on.md)), so with one remote nearly every badge is sky, whatever color its line is. The plan is to show a remote by its host's mark instead, and to give a badge its line's color. The boards are in [docs/design/host-marks](../design/host-marks/README.md). That only works if a line's color belongs to a branch, so the lines come first.

Decision 42 left this out because it meant deciding which line a branch is when several lead to it. Roga already decides that for the default branch elsewhere: it's the one the remote's `HEAD` names, and the commits that say where it is are its own newest, its upstream's and the remote's.

## Decision

**The default branch's line is always pink, and no other line is.** Its line is the one of first parents down from its newest commit, and from its upstream's and the remote's when those are elsewhere. So `main` is one color from its tip down, in whichever column it is and whether it's ahead of `origin/main` or behind it. When the two have each gone their own way, both lines are pink until they meet. A repository without a default branch has no pink line.

**Any other branch's line has a color that its name picks** from the other seven. It starts at the branch's newest commit and runs down to the newest commit of another branch, or to the default branch's line. A commit that's the newest of several branches goes by a local one before a remote's, and then by the first name. A remote's branch goes by its name there, so `origin/fix` picks the color `fix` would.

**When a lane beside it already has that color, the line takes the next one** that neither lane beside it has, as lanes did before. So two branches next to each other never share a color, and a branch can have another color while a neighbor has its own. With seven colors, branches further apart can share one.

**The color changes at a dot.** The line into a branch's newest commit from above keeps the color of the branch above, and the dot and the line below it have the branch's own.

**A line from a merge has the color of the branch it leads to**, when it leads to a branch's newest commit, so that a merged branch is one color from the merge down. A line that brings the default branch into another isn't pink, because only the default branch's own line is.

**A line that's no branch's takes its column's color**, as before, leaving out pink. Most are branches that were deleted once they were merged. A merge's message often names the branch, but anyone can change that text, and a pull request's says it in its host's own way, so Roga doesn't read it.

**A worktree's line has the color of its commit's line**, since its changes would go on that branch. The line in a file's history has the color of the line `HEAD` is on.

Which branch is checked out changes no colors, because history stays as it is when a window goes from one worktree to another ([decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md)).

## Consequences

- A branch made from `main` changes color where it leaves it, even when it goes on in the same column.
- A branch keeps its color from one launch to the next, and usually when other branches come and go. It can change when a branch beside it picked the same one.
- A badge doesn't have its line's color yet. Until it does, a sky badge can sit on a line of any color, as it could before.
- The color a name picks comes from a hash that Roga works out itself (FNV-1a), because Swift's own gives a different answer in every launch.
- `LaneLayout` takes the branches when it's made, and history is loaded again whenever a ref moves, so lanes never have the colors of refs that have changed.
- On a generated history of 800,000 commits with 3,000 branches, the first screen and the rest took as long to load as before, about 0.1 and 0.4 seconds.
- Tests follow the default branch down the test repositories' histories, and check that every commit on its line is pink and that no other is. Others check that a branch changes color at its newest commit, that neighbors differ, and that a branch keeps its color when another arrives.
