# Resolving conflicts

Boards for replacing the way conflicts get resolved in the changes pane. They're on the "Resolving conflicts" page of Roga's [design canvas](https://claude.ai/artifact/4WQVua6gwKqSBoiRdf2FhX#page-conflicts), under that page's older rows, because the canvas already has as many pages as it can hold. [`boards.py`](boards.py) draws every board. A is the one that's built ([decision 203](../../decisions/0203-check-what-to-keep-of-each-conflict.md)), and the others are here for what they had in their favor.

They start from the band that [decision 60](../../decisions/0060-resolve-conflicts-in-the-diff-panel.md) added over each conflict, as [decision 140](../../decisions/0140-draw-a-conflicts-band-and-its-sides-as-the-canvas-does.md) drew it. The story is one merge that stops on three conflicts in two files, one of each kind: both sides belong, the two have to be combined, and one side has to win.

- **Today**, which is how it was up to 0.0.23: the band, then Mark Resolved on each file, then Commit Merge.
- **A, check what you keep.** Each conflict is a card, and each version in it is one big button with the check that stages a file. An agent's answer is one more version, unchecked.
- **B, switch in place.** One place in the file with a switch over it. Pointing at a name previews that version, and a click keeps it.
- **C, one at a time.** Resolving takes the window, with both versions side by side, the result under them, and Return to go on.
- **D, start from an answer.** The agent resolves what it can first, and you accept or change each answer.

A to D share these changes, which came with A:

- Mark Resolved goes. Decision 60 had it so that someone looked over the whole file before it counted. When a file's last conflict has an answer, its dashed box becomes a checked one and Roga runs `git add`. Unchecking it runs `git update-index --unresolve`.
- The pane counts the conflicts left, with arrows to the next one.
- The words each side changed are marked against the version both started from, which `git merge-file --diff3 -p --object-id` gives without touching the file.
- Your own lines are typed in place.
- An agent's answer never checks itself.

After those come a clickable board that switches between today and the four options, A's card in every state, light and dark, and A's window in the dark.

## Regenerating the boards

Read `project/canvas.json` from the canvas into a folder first, so that the merge starts from what's live, then:

```bash
uv run docs/design/conflicts/boards.py --out <folder> --canvas <folder>/project/canvas.json
```

It writes the `Cn-*.dc.html` boards into `<folder>/project/` and replaces only the `Cn-` boards and the `tCn` and `nCn` notes in that `canvas.json`. The window, the history rows and the icons come from [`../message-box/boards.py`](../message-box/boards.py).
