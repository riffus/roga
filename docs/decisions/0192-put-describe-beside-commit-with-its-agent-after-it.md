# 192. Put Describe beside Commit, with its agent after it

Accepted on 2026-12-16. It moves the button from [decision 180](0180-lay-the-message-box-out-like-an-agents-prompt.md), puts the agent's icon from [decision 161](0161-show-an-agents-icon-in-place-of-its-name.md) where its chevron was, and has it say when it describes every change, which it has done since [decision 186](0186-describe-the-changes-staged-or-not.md).

## Context

The row under the message was New commit, Describe, the shield, and Commit at the far end. So the first of the two things someone does there was in the middle of the settings, away from the second.

Describe had the agent's icon before the word and a chevron after it. The icon said which agent a click runs, but changing it was the chevron's job, at the other end of the button.

With nothing staged, Describe reads every change, because Commit then takes every change. Commit says so, as Stage All and Commit. Describe looked the same either way, so it wasn't clear that it would work, or what it would read.

## Decision

**Describe is right before Commit.** The left of the row has what the commit is, New commit and the shield, and the right has what there is to do, in order. Describe stays flat until the pointer arrives, so Commit is still the only filled button. While an agent writes, Stop takes Describe's place there. Afterward Undo comes before Rewrite rather than after it, so that neither Rewrite nor Commit moves.

**The agent's icon takes the chevron's place.** A click on the word runs the agent, and a click on the icon opens the popover for choosing another. So the icon that says which agent it is is also what changes it. It has a darker gray than the rest of the button under the pointer, since without a chevron nothing else says it does something of its own. A custom agent has no icon, so it's still named in the words and keeps the chevron.

**Describe and Commit have the same room inside:** 11 points on either side of the words and 7 on either side of what's after the line. Describe had less at first, so the two looked uneven side by side.

**With nothing staged it says Describe All,** beside Stage All and Commit. The rule stays what it was: Describe reads what Commit would take. With some files staged it says only Describe, as Commit then says how many files it's for. Rewrite says Rewrite either way.

**Resolve and Fix have the agent last too,** and so does Try Again after a fix that failed, which didn't show the agent before. They kept the icon before the word and a chevron after it at first, but then the same icon was something to read on one button and something to press on another. They keep their orange line all the time, since each stands alone in a file's row or a dialog. The plain Try Again in a note about a failure only runs the same agent again, so it has no icon.

**Short of room, the icon goes and the word stays.** It was the other way around, but an icon alone would now leave nothing that describes. It's the last thing the row gives up, since an agent can then be chosen only from Changes > Describe With. After that, Describe and Commit go onto a second line together, with room for all their words again.

## Alternatives considered

- **Asking whether to stage everything first,** when nothing is staged. Describing doesn't need anything staged, and Stage All and Commit does it anyway, so the question would stop someone for nothing.
- **Reading only what's staged,** as Tower and GitKraken do. Agents often change a whole worktree for one task, and then staging is a step that says nothing. VS Code reads what's staged, or everything when nothing is, as Roga does.
- **A choice between all and staged** while some files are staged. Describing everything would then give a message for a commit nobody is making.
- **Describe Staged,** beside Describe All. The box says `Describe the changes in 4 staged files` right above it, and Commit says `Commit 4 Files` right beside it.

## Consequences

- The button is narrower than it was, by the chevron. Without its icon it's wider than the icon and chevron alone were, so in a panel about 320 points wide Commit goes onto a second line sooner.
