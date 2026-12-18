# 197. Outline the message box, give Describe a chevron, and say what's staged

Accepted on 2026-12-18. It draws the message box over the files from [decision 189](0189-show-every-changed-file-in-one-scroll-under-the-message.md) as a field of its own, and changes the buttons that run an agent from [decision 192](0192-put-describe-beside-commit-with-its-agent-after-it.md): the agent's icon goes back in front of the words, and a chevron comes after the line. The boards are on the design canvas's Commit box page, under Message box, and their generator is in `docs/design/message-box/`.

## Context

Over the files, the message box was white on the pane's white, with only the line under it. Clicking the uncommitted row in history opened a pane where nothing asked to be typed in. The placeholder was the only sign it was a text box.

Describe had the agent's icon after a thin line, where Commit beside it has a chevron. So the two buttons at the end of the row were cut the same way but read differently: Commit's second part was a menu, and Describe's looked like a second icon button.

The row over the files said how many had changed, but not how many were staged. Commit said Commit 2 Files, a pane away from the checks that changed the number.

## Decision

**Over the files, the box is a rounded field with an edge,** 10 points inside the pane and 12 points round at the corners, as an agent app's prompt is. While the cursor is in it, in the window that has the keyboard, the edge turns the brand's orange and a pale ring of it, 3 points wide, goes around outside, as a focus ring does. While an agent writes the message, the edge is orange and the light goes around it (decision 68), without the ring. The box at the foot of the panel, in a narrow window, stays as it was, since the line over it is its edge there.

Four ways were drawn: the edge, a raised card with a shadow, a gray well, and a warm tint over the whole box. The edge asks to be typed in without taking color from Commit, and the ring says where the cursor is the way macOS does.

**Describe, Resolve, Fix and Try Again have the agent's icon in front of their words, and a chevron after the line,** as Commit does. The icon says which agent a click runs, and the chevron opens the popover for choosing another. A custom agent has no icon, so the words still name it. Short of room, Describe is the word alone, as before.

**Describe has a gray edge at rest,** as the field does, so it reads as a button beside Commit without a fill. Commit is still the only filled button. The orange line takes the edge's place for the pointer and while the popover is open. The part under the pointer, the words or the chevron, fills gray.

**The row over the files says how many are staged,** after the lines, as in `4 files +6 −1 | 2 staged`, in Commit's orange, which the checks have too (decision 191). The thin line before it is the one between how much is uncommitted and what an agent is doing in history's row. The words come with the first staged file and go with the last. A file that's only partly staged counts, as Commit counts it. With every file staged they say `all staged`. In a row narrower than 440 points the lines go, and the words stay.

## Alternatives considered

- **A tab on the field's top edge for an agent working in the worktree,** with its mark, what it's doing and for how long. History's selected row says the same thing a little to the left at the same moment, so the tab only repeated it. The line inside the box, a drawer under it, words in the row of buttons and the strip over the pane were drawn too, and each repeated the row the same way.
- **The ring at rest,** with the edge orange all the time. Then it couldn't say where the cursor is, and the box would share Commit's orange while nobody types.
- **The tint inside the edge.** It's drawn on the canvas too. The plain field stands out without it, so it's left for later.
- **The staged count on a pale orange pill,** or in the box's row. A filled shape with a number reads as a badge, which the row has nowhere else, and in the box's row it would sit beside Commit 2 Files, which says the same thing.

## Consequences

- The field takes 20 points of the pane's width and height, so its text starts 24 points from the pane's side rather than 14.
- Describe is about 14 points wider, with the icon and a chevron where it had only the icon. In the panel at the foot of a narrow window, which still has the count in its row, New commit says New at 500 points.
