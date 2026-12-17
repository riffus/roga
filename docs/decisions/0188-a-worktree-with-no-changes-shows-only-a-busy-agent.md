# 188. A worktree with no changes shows only a busy agent

Accepted on 2026-12-15. It changes which worktrees have a row under [decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md), and what a row starts with under [decision 181](0181-say-how-much-is-uncommitted-first-in-every-worktrees-row.md). Partly superseded by [decision 193](0193-a-selected-row-with-nothing-in-it-gives-way-to-its-commit.md), which lets a selected row go once nothing is left in it and selects the commit `HEAD` is on. The rest of this decision still holds.

## Context

A worktree had a row at the top of history while an agent there had anything to say, and a finished agent did until two minutes after someone looked at the worktree. When the agent had committed its work, or had only answered a question, the row read `No changes` and then the first line of its reply. There was nothing in it to review, commit or answer.

With an agent at work, `No changes` said what the row's smaller, filled dot says already, and it took room from the agent's words.

## Decision

**An agent that finished shows in history only while its worktree has uncommitted files.** With none, a git worktree has no row. A jj workspace keeps its row, since its working copy is a change, but the row says nothing about the agent.

**An agent that's working, waits for someone or stopped with an error always shows,** with or without files. So does a finished one while git can't list the worktree's files, since there may be some.

**With no uncommitted files, the row starts with the agent,** as in `Run the tests` after its mark, with no `No changes` and no thin line before it. A jj workspace's badge still comes first, and so does a merge or a rebase that's underway, as in `Merging | Run the tests`.

**A row someone has selected stays until they select something else,** as before, so that it doesn't go while they look at it. Once its agent has finished, it says `No changes`.

The sidebar's mark, the title row's `1 finished`, the refs card and the branch's line under history still say that the agent finished.

## What we left out

- **Letting a selected row go as its agent finishes,** and selecting the commit the worktree is on. The panels would change without a click, and someone following an agent's changes from one turn to the next would have to select the row again each time.

## Consequences

- An agent's words move to the right once, when the first file changes and the row starts with `1 changed file`, and back if the agent commits and goes on working. Decision 181 kept them in place, with `No changes` before them.
- Clicking `1 finished` in the title row shows a worktree that may have no row, and then the commit it's on is selected, as [decision 177](0177-open-a-worktree-on-its-changes-or-its-commit.md) has it. That's often the commit the agent just made.
- A finished agent with no changes also comes last among the refs card's worktrees, because the card and history share one order.
