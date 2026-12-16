# Workspace

Boards for a message box that floats at the foot of the graph, the way an agent app's prompt does, and for what the rest of the window becomes around it. They're on the Workspace page of Roga's [design canvas](https://claude.ai/artifact/4WQVua6gwKqSBoiRdf2FhX#page-workspace), and [`boards.py`](boards.py) draws every board.

They start from the window as it was before decision 175 at 1440 by 900. With the uncommitted row selected, it had two rows of controls before any history, five rows of history, and the message in a corner of the file list. What was going on with one worktree was spread over its tab, the branch row, the first row of history and the message box.

The composer brings those together in three parts:

- **The strip** is always there. It has the branch, what its agent is doing, and what there is to push, pull or fetch.
- **The card** above the strip holds the message and its buttons. It shows only while uncommitted changes are selected.
- **The lip** on top says what's waiting or what just happened: uncommitted files and the draft's first line, an approval, conflicts, or a new commit with Undo.

Only one button is ever filled with orange, and it's whatever comes next.

The page has four ways to lay out the window around it, each with the uncommitted changes selected and then with an older commit selected:

- **A** floats the composer over today's graph and changes nothing else but the branch row, which goes. The composer needs about 200 more points of height at the moment history is shortest, and they come out of the diff.
- **B** puts it along the bottom of the window, where agent apps have it. It never moves, but it floats over code, and it has nothing to do with the commit above it once it folds.
- **C** puts the review beside a graph that runs the full height. About 23 rows of history show instead of five, and the diff is as tall as today's and about 15 columns wider. History loses its author, date and hash columns, and the refs panel becomes a card that opens from the branch's name.
- **D** is C with a live row at the top of the graph for every worktree that has uncommitted files or an agent with something to say, each on its own lane. The tabs go, and the title row counts agents by state.

After those come the composer in every state, in both appearances, three options for the rows at the top (T1 to T3), three for the refs (R1 to R3), and a prototype of D and C that you can click through.

## Decided

- **D, starting with C.** Decided on December 14, 2026. C is built as [decision 175](../../decisions/0175-float-the-commit-message-over-a-graph-beside-the-review.md) has it, and the rest of D as [decision 176](../../decisions/0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md) does, with T3 for the title row and R1 for the refs.
- **The composer is gone from the graph** since December 16, 2026. [Decision 189](../../decisions/0189-show-every-changed-file-in-one-scroll-under-the-message.md) put the message over the changed files, as the [Changes boards](../changes/README.md) draw it, and the branch in the title row. The worktrees' rows, the title row and the refs card are still these boards'.

What's built differs from the boards in a few ways:

- The lip isn't tinted amber or red, and only its words have color.
- The short relative time on each commit's row isn't there. The author, date and hash give way by width, as they always have, and beside the review there's room for the hash alone.
- Maximize covers history with the old layout.
- The composer's row starts with how much is uncommitted, as `3 files +31 −6`, where the boards have a plus, and opens the same menu ([decision 180](../../decisions/0180-lay-the-message-box-out-like-an-agents-prompt.md)). Merges, conflicts and a missing email don't take the lip: the strip or an amber card in the box says them.
- The repository's name in the title row opens a menu of every worktree, which the boards have no place for, since only the busy ones have rows.
- With more than six rows for worktrees, or three in a narrow window, the last one shows the rest.
- The refs card keeps what the panel did: folders, the branches only on remotes, submodules, picking several branches and the menus. A click on a branch leaves it open. What the branch's popover said is behind **Details** at its foot.

## What the live rows needed

- **More than one row above the commits.** `WorkingTreeLines` draws a row and a line for each worktree over the `LaneLayout`, so history isn't laid out again when a worktree changes. Each line keeps clear of the others and of the commits' lanes.
- **Worktrees with a detached `HEAD`.** History starts from each worktree's `HEAD` as well as the refs, so commits there that no ref leads to are in it, and it's the same history in every worktree.
- **Branches far down.** A line longer than 100 rows is cut into two arrows, as the graph's own lines are, so the row of a worktree on an old branch doesn't visibly reach its commit.
- **No more looks at the disk.** The rows use the uncommitted files that `RepositoryList` already counts for the sidebar.

## Still to decide

- **One place for Push and Pull.** The strip shows whichever comes next, so you can't click either from memory.

## Regenerating the boards

Read `project/canvas.json` from the canvas into a folder first, so that the merge starts from what's live, then:

```bash
uv run docs/design/workspace/boards.py --out <folder> --canvas <folder>/project/canvas.json
```

It writes the `Wk-*.dc.html` boards into `<folder>/project/` and replaces the Workspace page's boards and notes in that `canvas.json`, leaving every other page alone. Publish those files to the canvas.
