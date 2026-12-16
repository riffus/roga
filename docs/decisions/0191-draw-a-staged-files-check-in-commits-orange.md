# 191. Draw a staged file's check in Commit's orange

Accepted on 2026-12-16. It changes how the checks from [decision 189](0189-show-every-changed-file-in-one-scroll-under-the-message.md) look, and adds one use to what the orange is for in [DESIGN.md](../../DESIGN.md).

## Context

A staged file's box was filled with ink, the strongest mark there is without a color, which otherwise fills the main button of a dialog. It was on every staged file's row, so the files someone was done with stood out the most, and in dark mode the boxes were nearly white. We drew eight others beside it, in light and dark.

## Decision

**No box is filled at rest.** Each has the panel's color and an outline. A staged file has a check in its box, and one that's partly staged has a dash. A file with conflicts keeps its dashed box.

**The check and the dash have Commit's orange,** because they mark what Commit would take. Without a color, a staged file and one that isn't looked nearly alike at a glance.

**The outline turns orange once all of the file is staged.** It stays gray around a dash, as it is around an empty box, so a file with something left to stage looks closer to the ones that aren't staged than to the ones that are.

**Under the pointer, a box has a pale orange fill.** The rest of the row folds the file or opens it, so the fill says that a click on the box does something else, in the color that click puts there. It's the same for a box that's empty, checked or has a dash. A file with conflicts can't be staged, so its box stays as it is.

**The checks are orange whatever Commit is doing.** Commit is gray until there's a message, and checks that changed color while someone types would draw the eye for nothing.

## Alternatives considered

- **A gray outline around every box,** with only the check in orange. We tried it in the app first. The check is small, so with several files in a row it took a closer look to find the one that wasn't staged.
- **A gray outline with a check in ink.** It's calmer and leaves the orange to the buttons, but the two kinds of file are harder to tell apart, and nothing ties the check to Commit. It's what to go back to if the orange turns out to be too much beside the orange `M` of a changed file.
- **A box filled with orange.** It looks the most like Commit, and is as heavy as the ink was. With one on every row, Commit is no longer the one orange thing to press.
- **A box with an orange tint.** It turns muddy on a selected row, and in light mode it's close to the pink behind removed lines.
- **A box filled with gray.** A light gray looks like a check that's turned off, and a darker one is still a column of blocks.
- **A green tint.** Green already says that a file or a line was added, right beside it.
- **A round box.** It looks like a choice of one from several, and in Claude's and Codex's apps a round check means that a file was viewed, while this one changes git's index.

## Consequences

- With nothing staged, Commit takes every change, so it can be orange over boxes that are all empty. That was so before, but it's easier to notice now that the colors match.
