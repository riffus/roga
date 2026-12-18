# Message box

Boards for making the message box at the top of the changes pane stand out from the files under it, and for drawing Describe as a split button shaped like Commit. They're on the Commit box page of Roga's [design canvas](https://claude.ai/artifact/4WQVua6gwKqSBoiRdf2FhX#page-commitbox), under that page's older rows, because the canvas already has as many pages as it can hold. [`boards.py`](boards.py) draws every board.

They start from the pane as [decision 189](../../decisions/0189-show-every-changed-file-in-one-scroll-under-the-message.md) left it. Picking the uncommitted row in history puts the message over the files, on the same white, with only a line between the two, so nothing says you can type there, and clicking into it changes nothing but the cursor.

Each option is drawn at rest, with the cursor in it, and written with the cursor back in the files:

- **A, outlined.** A 1-point border with 12-point corners, 10 points in from the pane's sides, around the text and its buttons. With the cursor in it, the border turns Commit's orange with a pale ring outside. It takes back part of [decision 98](../../decisions/0098-buttons-in-a-row-under-the-message.md), which dropped the card when the box sat at the foot of the panel.
- **B, raised.** No border, a soft shadow that grows as the cursor goes in.
- **C, a gray well** that turns white as the cursor goes in.
- **D, a warm tint** across the band, which deepens as the cursor goes in.

Describe, in A to D, is the default agent's icon and the words, a thin line, and a chevron that opens the agent picker. It has a gray edge at rest and the agent's orange line from [decision 68](../../decisions/0068-mark-an-agents-commands-with-an-orange-line-rather-than-sparkles.md) under the pointer. That takes back part of [decision 192](../../decisions/0192-put-describe-beside-commit-with-its-agent-after-it.md), where the icon came after the words and opened the picker itself.

After those come Describe in every state, light and dark, A in the whole window, and a clickable board of A whose Tweaks switch it to the others.

The rows after that explore A further:

- **An agent at work, around A.** Five places to say what the worktree's agent is doing while the uncommitted row is selected: a tab on the box's top edge, a line inside the box, a drawer under it, the box's row, and the strip over the pane. Since decision 189, a working agent shows only in history's row and the sidebar.
- **The tab in every state,** light and dark: working, with the cursor in the box, waiting, finished, stopped with an error, two sessions, Describe writing too, and a narrow pane.
- **Try it with an agent:** A with the tab, where an agent works, asks for approval, works again and finishes, and history's row follows it.
- **A, filled with D's tint:** D's warm tint inside A's rounded box, at rest, with the cursor in it, and with the tab.
- **How many are staged:** today, where only Commit says it, then 2 staged in orange words in the files' row, as a pale orange pill there, and in the box's row. Then the orange words in every state, from nothing staged to everything, light and dark.

## Decided

[Decision 197](../../decisions/0197-outline-the-message-box-give-describe-a-chevron-and-say-whats-staged.md) has these, from December 18, 2026:

- **A, plain,** with its orange ring only while the cursor is in the box.
- **The split Describe,** with the agent's icon in front and a chevron after the line. Resolve, Fix and Try Again changed with it, since they share the agent's popover.
- **The staged count** in orange words after the lines in the files' row, after the thin line history's row has between its words, which the user picked over the dot first drawn.
- **No agent around the box.** The tab looked right, but history's selected row says the same thing just to the left of it, so every place drawn here only repeated that row. The boards stay as the record.

## Still to decide

- **The tint.** D's tint inside A's edge is drawn, and left for later.
- **Where the cursor goes.** Whether a click on the uncommitted row puts the cursor in an empty message. Moving through history with the arrow keys shouldn't.

## Regenerating the boards

Read `project/canvas.json` from the canvas into a folder first, so that the merge starts from what's live, then:

```bash
uv run docs/design/message-box/boards.py --out <folder> --canvas <folder>/project/canvas.json
```

It writes the `Mb-*.dc.html` boards into `<folder>/project/` and replaces only the `Mb-` boards and the `tMb` and `nMb` notes in that `canvas.json`, under whatever else the Commit box page has. The Commit box page's own generator replaces every board on that page, so regenerating it drops these boards from the index until this one runs again.
