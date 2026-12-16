# 177. Open a worktree on its changes, or the commit it's on

Accepted on 2026-12-15.

## Context

Going from one worktree to another of the same repository selects the new one's row for uncommitted changes, or with none, the commit `HEAD` is on ([decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md)). Picking another repository in the sidebar selected nothing, so the panels stayed empty until a click.

Selecting that row lists the files with `git status` and reads the first one's diff, and selecting a commit reads its files. In a repository the size of Linux, history takes about a second to order after its first screen ([decision 49](0049-look-again-at-what-changes-on-disk.md)), and selecting a row there can take seconds. Doing both at once would slow the graph down.

## Decision

**The first time a window shows a worktree, its row for uncommitted changes is selected once history has loaded,** or with no uncommitted files, the commit `HEAD` is on, as going between worktrees does. That covers a repository picked in the sidebar, one opened or added, and the worktree a window opens on at launch. Until then the graph has git and the main thread to itself. In a jj workspace, whose working copy always has a row, that row is selected.

**Anything selected before then stays.** A commit someone clicks while history loads keeps its row.

**A worktree the window has shown before keeps what was selected.**

**When the changes that are selected go, the commit `HEAD` is on takes their place,** as after discarding the only changed file, or a commit or a stash in a terminal. The panels were left empty then at first. If history hasn't read the new commit yet, the one before shows until it has. In a file's history the file's newest version is selected. Undoing the discard selects the changes again.

**A click can't leave history with nothing selected.** A click on the empty space below the last commit, or a Command-click on the only selected row, keeps the selection. Both used to clear it, as they do in other Mac lists, and that only emptied the panels: no command needs an empty selection. Roga itself still selects nothing when it has nothing to select, as while history loads or when a stash is showing.

## What we left out

- Selecting the row at once and reading the files once history has loaded. The row would look selected over empty panels for that second.

## Consequences

- In Linux, the files and the first diff, or the commit's files, show about a second after the graph's first screen, and a big commit can take longer. In a small repository they show with it.
- A window keeps the history and the selection of the last eight worktrees it showed. One it showed before those opens as it did the first time.
- Loading history again, after a reload or in another order, doesn't change what's selected.
