# 190. Dash the graph down from what isn't pushed

Accepted on 2026-12-16. It adds to the lines from [decision 42](0042-run-each-line-down-to-its-parent-in-its-lanes-color.md) and to the worktrees' rows from [decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md).

## Context

History showed what isn't pushed only by where the badges are: the branch's is above its upstream's, with the commits to push somewhere between. With other branches in the same rows, or with the upstream's badge scrolled out of view, you had to follow the line to tell which commits those were. A branch that was never pushed has no upstream's badge to look for at all. Pointing at the count on Push tints its commits, but only the current branch's, and only while the pointer is there.

## Decision

**A commit that no remote has sends a dashed line down to its parents.** The dashes stop at the first commit a remote has, so the solid part of the graph is what's on a remote and the dashed part is what's only here. It goes for every branch, not only the one that's checked out.

**The line down from uncommitted changes is dashed too,** in every worktree's row that has some. They're a step further from being pushed, and their hollow dot still tells them from a commit. A worktree whose row is there only for its agent, with nothing uncommitted, keeps its small filled dot and a solid line.

**A commit is pushed when any remote's branch leads to it,** whatever the branch is called and whichever remote that is. So a topic that was merged on the remote isn't dashed, though its own branch was never pushed. A tag doesn't count, since git doesn't say which tags a remote has.

**A repository with no remote's branches has no dashed commits.** Every commit would be, and there's nothing to tell apart.

**Only the lines change.** Dots, colors, badges and text stay as they are, and a line keeps its lane's color.

## Alternatives considered

- **Dashing only the checked-out branch's commits,** as fading does for the ones it's missing. Work that's only on this Mac is worth seeing wherever it is, and another worktree's branch is often an agent's.
- **Hollow dots for the commits.** A hollow dot already says that a row isn't a commit.
- **Going by the branch's upstream.** A branch without one, which is what most new branches are, would have shown nothing.

## Consequences

- The commits a pull would bring in are [faded](../main-window/title-row.md) and these are dashed, so a branch that has diverged shows both sides of it.
- It's as current as the last fetch, as the counts are. A push or a fetch moves the remote's branches, and history loads again.
- `History.unpushed` is worked out as history loads, from what the remotes' branches lead to. On a million commits that took about 80 ms more in the background, and the first screen took as long as before.
- At most 10,000 commits are dashed, from the top. Only a history that shares nothing with its remotes has more.
