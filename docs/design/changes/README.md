# Changes

Boards for moving the commit message from the foot of the graph into the changes pane, and for making the file list and the diff one scroll there, the way Claude and Codex show changes. They're on the Changes page of Roga's [design canvas](https://claude.ai/artifact/4WQVua6gwKqSBoiRdf2FhX#page-changes). [`boards.py`](boards.py) draws every board, and [`tideline.py`](tideline.py) has the files they show.

They start from the window as it is after [decision 180](../../decisions/0180-lay-the-message-box-out-like-an-agents-prompt.md), at 1440 by 900. The message floats over history, on the other side of the window from the files it's about, and the pane beside it has a list of files with one file's diff under it.

In all three options, each file is a row that opens to its diff, and its check stages it. Lines that didn't change fold to “19 unmodified lines”. The count at the top of the pane opens the file tree as a popover, and the button beside it turns on side by side. When a commit is selected, the message folds to a bar that says how many files are uncommitted.

- **A** puts the message at the top of the pane. Checking a file folds it where it is, so there's one list instead of Unstaged and Staged. When you scroll, the message shrinks into the row with the count. With a commit selected, the commit's own message goes where yours was. The branch, Push and Fetch move to the title row.
- **B** puts the message at the foot of the pane with its branch strip, and keeps the Unstaged and Staged lists. Checked files drop into the staged list right above the message. Together they take about 280 points from the diff.
- **C** keeps the message as a one-line bar that opens when you click it. It narrows the graph to 340 points and shows diffs side by side by default, which leaves about 50 columns a side.

After those come a prototype of A and B with the same files, A up close (the small bar, the tree and the expanded view), and every state of a file's row.

## Decided

- **A.** Decided on December 16, 2026. It isn't built yet.
- **One scroll is fast enough.** [Decision 9](../../decisions/0009-diff-view-uses-textkit-1.md)'s text view shows one file at a time, so [a prototype](../../../prototypes/one-scroll/README.md) put all 12,914 files between two Linux releases in one scroll. A step of scrolling takes about 4 ms, where one file alone takes about 3.

## Still to decide

- **Selecting across files.** In the prototype each file is a text of its own, so a selection can't go from one file into the next.
- **Checkboxes.** [Decision 30](../../decisions/0030-stage-and-commit-beside-history.md) turned them down because they'd be Roga's own state. These show Git's index, so that reason doesn't hold, but a partly staged file now needs one diff with both halves in it.
- **Narrow windows.** There's no board for a window without room for the pane beside the graph, or for the title row there once A moves the branch into it.

## Regenerating the boards

Read `project/canvas.json` from the canvas into a folder first, so that the merge starts from what's live, then:

```bash
uv run docs/design/changes/boards.py --out <folder> --canvas <folder>/project/canvas.json
```

It writes the `Ch-*.dc.html` boards into `<folder>/project/` and replaces the Changes page's boards and notes in that `canvas.json`, leaving every other page alone. Publish those files to the canvas. The window's frame, the sidebar and the graph come from [`../workspace/boards.py`](../workspace/boards.py).
