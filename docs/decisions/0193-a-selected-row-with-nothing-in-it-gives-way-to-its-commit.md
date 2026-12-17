# 193. A selected row with nothing in it gives way to its commit

Accepted on 2026-12-17. It partly supersedes [decision 188](0188-a-worktree-with-no-changes-shows-only-a-busy-agent.md), whose selected rows stayed until something else was selected, and extends what [decision 177](0177-open-a-worktree-on-its-changes-or-its-commit.md) selects when the changes go.

## Context

Decision 188 kept a worktree's row at the top of history while someone had it selected, so that it didn't go while they looked at it. A row with no uncommitted files is there only for its agent, so once the agent finished, or moved to another folder, the row said `No changes` and the panels under it were empty. A session that starts in a repository's main folder and then goes to work in a worktree does that. The row went at the next click, and until then it looked like a bug.

Since decision 177, when the changes go, the commit `HEAD` is on is selected in their place, so the selection has somewhere to go.

## Decision

**A worktree's row goes once nothing is left in it, even while it's selected,** and the commit `HEAD` is on takes its place, as when the changes go under decision 177. That happens when its agent finishes and leaves no uncommitted files, and when the agent goes to another folder. An agent that waits for someone or stopped with an error keeps its row, as before.

**The row is selected again if it comes back before anything else is selected,** as when the agent starts its next turn or a file changes. Someone following an agent from one turn to the next keeps following it, which is why decision 188 kept the row. Once something else is selected, the row comes back and the selection stays where it is.

## What we left out

- **Keeping the row and saying that the agent finished.** The sidebar's mark, the title row's `1 finished` and the refs card say that already, and the panels would still be empty.

## Consequences

- History moves up by a row as the row goes, under the pointer, as it does after a discard.
- The panels change twice without a click: to the commit as the row goes, and back to the changes as it returns.
- It covers changes that go for any reason. After a discard or a commit in a terminal, changes that come back while that commit is still selected are selected again, as undoing a discard already did.
