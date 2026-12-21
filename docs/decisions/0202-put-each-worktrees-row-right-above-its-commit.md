# 202. Put each worktree's row right above its commit

Accepted on 2026-12-21. Partly supersedes [decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md), where every busy worktree had a row above the first commit, with a line of its own down to the commit it's on, and history had at most six of those rows, or three in a window where history is above the panels. It also changes [decision 15](0015-uncommitted-changes-as-a-row-in-history.md), whose row for uncommitted changes came before the first commit. What those rows say, how a click on one shows its worktree, and the order git lists the worktrees in still hold.

## Context

With every row at the top, a worktree's line ran down past whatever came between the first commit and its own. In a repository with a few branches, the line of a worktree on `main` ran past ten commits of another branch before it reached `main`'s, and at a glance it looked like part of that branch. The row said what was going on, but only its line said where, and the line was the hard part to follow.

The branch a worktree is on is the context for what its agent is doing and what its files change. Next to the branch, the row would say both at once.

## Decision

**A busy worktree's row is right above the commit its `HEAD` is on.** That's the newest commit of its branch, or the commit a detached `HEAD` is on. The row's line is short, from its dot into that commit's. It's in the commit's own column when no line comes into the commit's row there, as over a branch's newest commit, so that it looks like the branch going on. Otherwise it's in the first free column and curves into the dot. The commits' lines that pass the commit on their way down go on straight through the row, faded or dashed as they are below it.

**Several worktrees on one commit have their rows above it in the order git lists them,** each with its own line into the dot.

**A worktree that's on no commit history has, such as on a branch with no commits yet, has its row at the top,** with a dot and no line. So does one whose commit history hasn't reached yet, until it does.

**Every busy worktree has a row.** History no longer stops at six or three, and the row that said `3 more worktrees`, and `Show fewer worktrees` once they all showed, is gone. The rows are spread through history now, so they don't crowd its top.

**This worktree's row goes by the same rule,** so it's above the commit `HEAD` is on rather than always first. In a file's history it's still at the top, since the commit `HEAD` is on may not have changed the file.

**The first commit in view stays where it is** as rows come and go, for someone who has scrolled down to read. At the top of the list, a new row is there to see instead, as before.

## What we left out

- **Laying out the graph again with the rows in it.** Laying out all of Linux takes seconds, and a worktree can go from clean to changed at any moment. The rows are still drawn over the layout, and only the commits below a row move down for it.
- **Keeping a limit on the rows.** It chose which rows to leave out when they crowded the top of history, and they don't any more.

## Consequences

- A row is next to the branch it's on, so what an agent is doing and where it's doing it read together. A worktree's line no longer runs past other branches' commits, and is never cut into arrows.
- The commits below a row move down a row when it comes and back up when it goes, which decision 176 avoided by keeping the rows above them. The selected commit or row stays selected wherever it moves to.
- A worktree on a branch far down has its row far down too, out of view. The counts in the title row ([decision 187](0187-count-only-the-agents-that-need-someone-in-the-title-row.md)) still go to an agent that waits, and the menu on the repository's name and the refs card still list every worktree.
- A new commit is usually the newest in history, so once someone commits, their worktree's row is near the top again.
- A repository with many worktrees on one commit, such as new ones from `main`, has a stack of rows above that commit, however many there are.
