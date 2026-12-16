# 189. Show every changed file in one scroll under the message

Accepted on 2026-12-16. In a wide window, this replaces the composer over the graph from [decision 175](0175-float-the-commit-message-over-a-graph-beside-the-review.md) and the files over one file's diff beside it. It brings back the checks that [decision 30](0030-stage-and-commit-beside-history.md) turned down, there, and the branch goes to the title row ([decision 187](0187-count-only-the-agents-that-need-someone-in-the-title-row.md)). A narrow window, blame and everything under history keep what they had.

## Context

Decision 175 put the message at the foot of the graph, like an agent app's prompt. But the message is about the changes, and they were on the other side of the window. Beside history the pane was also split twice, with a list of files over the diff of one of them, so reviewing five files took five clicks, and neither half was tall.

Claude's and Codex's apps show changes as one scroll: each file is a row that opens to its diff, with a check that stages it. We drew three ways to do that here, on the [Changes page of the design canvas](../design/changes/README.md), with the message at the pane's top, at its foot, or as one line that opens. We chose the top.

[Decision 9](0009-diff-view-uses-textkit-1.md)'s text view shows one file at a time, so the open question was speed. The [one scroll prototype](../../prototypes/one-scroll/README.md) answered it with the 12,914 files that change between two Linux releases.

## Decision

**The pane beside history is one scroll.** It has the message, then a row of buttons that stays at the top, then every file with its diff under it. A file's row stays at the top while its diff goes by.

**The message is over the files,** while the uncommitted changes are selected. It's the same message box, without the count of changes, which the row under it has. It goes from edge to edge, with only the line under it. The sketches drew a card around it, as it had over the graph, but nothing scrolls behind it here, and the card took 20 points each way from the text and the buttons. When the message scrolls away, the row takes its subject and Commit, and the buttons it has no room for go to its More menu. A click on the subject goes back to the message with the keyboard in it. With a commit, a comparison or a stash selected, its own message goes in the same place.

**A check stages a file.** It's empty, checked, or a dash for a file that's partly staged, and the one in the row of buttons does all of them. Decision 30 left checks out because they'd be a state of Roga's own. These show git's index, and change it, so that reason doesn't hold. A file that's checked folds where it is rather than moving to another list, so there are no Unstaged and Staged headings here. Conflicts still come first. They have a dashed box in place of a check until they're resolved.

**A partly staged file has a second row** under its diff, named Staged, with its own check and, once it's opened, the diff of what's staged. That keeps both diffs without mixing them.

**What's left out is a row that opens.** `19 unmodified lines` takes the place of git's `@@` header, and a press shows those lines in place. The buttons for a hunk are still on its row under the pointer. The function that git says the hunk is in was after the count at first. It's often only the type around it, or any line of a text file, and it was cut short whenever the buttons showed, so it's gone.

**A few files start folded:** the ones that are staged, deleted, or change more than 500 lines. Each says how many lines that is. Clicking the row opens it.

**Fold Every File lasts.** The button folds every file of what's selected, and the files of whatever is selected next start folded too, in every window and after Roga opens again. Open Every File goes back to the few above. At first a press lasted only until another commit was selected, so going through commits by their files took a press on each one. It isn't in Settings, because the button already says which way it is, as Side by Side does. Opening or folding one file is only for the commit it's in, and in a file's history that file still opens.

**Side by side is a switch in the row of buttons,** kept for every window. Both sides scroll together.

**The count opens the list of files.** It's a card with a filter and the same checks, as a tree or a list. A click on a file goes to it in the scroll. Files start as a tree now, in every panel, because the scroll already has them in a list.

**The title row has the branch** after the repository's name, then the counts that push and pull, and Fetch. How far the branch is from its upstream is in its tooltip and [the refs card](../main-window/refs-card.md) rather than in words. Push or Pull is still filled with orange once there's nothing to commit.

**The strip over the pane says one thing at a time,** as the composer's lip did: what Roga is doing or just did, with Undo, or a merge that's stuck partway, then an agent that waits for an answer, then how many files have changes while something else is selected. A click on that last one goes back to them. With nothing to say, it isn't there.

**One git reads every file's patch.** `PatchesLoader` splits the output into files as it arrives, so the first files show before the last are read. Only the files near the ones in view have their text built, and the views are used again as files go by.

## Consequences

- The graph has the whole height of the window, with nothing floating over it, and the composer's shadow goes from [DESIGN.md](../../DESIGN.md).
- In the prototype, on an Apple M3 with those 12,914 files, the first ones showed after 0.2 seconds and all of them after 2.9. A step of scrolling took 3.9 ms, and 7.2 ms at the 99th percentile.
- A selection can't go from one file into the next, because each file is a text of its own. Copying from several files takes several copies.
- VoiceOver hears only the files in view. The list of files has all of them.
- While an agent works, a wide window says what it's doing only in its row in history and the sidebar. The branch's row said it as well, and its popover with the agent's sessions now opens only while the agent waits.
- The lines after a file's last hunk don't have a row that says how many there are, because the patch doesn't say how long the file is.
- There are still two layouts. A middle column under 677 points has the branch's row, the files and one file's diff under history, with the message under the files. Blame has its own panel in both.
- Find, the arrow keys, Space to stage, resolving conflicts, submodules and jj's commands are all in the scroll too.

## Alternatives considered

- **The message at the pane's foot,** with Unstaged and Staged lists over it. The files that are ready end up right above Commit, but the message and the branch's strip take about 280 points from the diff all the time.
- **The message as one line that opens,** beside a narrow graph, with the two sides beside each other by default. It leaves the most room for code, and hides what the commit will say while its files are being checked.
- **Keeping the files' tree beside the diffs.** It takes width from the code all the time, for something that's one press away as a card.
