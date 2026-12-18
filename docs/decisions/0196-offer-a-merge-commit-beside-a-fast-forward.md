# 196. Offer a merge commit beside a fast-forward

Accepted on 2026-12-17. It changes what [decision 65](0065-one-menu-for-a-commit-or-a-branch.md) offers for a branch that's only ahead of `HEAD`, and what Merge runs.

## Context

For a branch with commits that `HEAD` doesn't have, and none the other way, history's menu offered only **Fast-forward main to it**. Decision 65 left Merge out because `git merge --ff` would have fast-forwarded too and come to the same thing. Someone who wants a merge commit anyway, to keep a feature's commits together as one side of a merge, had to use the command line.

## Decision

**A branch that `HEAD` can fast-forward to offers both**, **Fast-forward main to it** and then **Merge it into main…**. Rebase still isn't offered there, since it would only fast-forward.

**Merge always makes a merge commit.** It runs `git merge --no-edit --no-ff`, in place of `--ff`, so it means the same thing wherever it's offered. `--no-ff` also goes past `merge.ff` set to `only`, as `--ff` did. Its dialog says `Git creates a merge commit.` every time.

A fast-forward still runs `git merge --ff-only` straight away, without asking.

## Consequences

- **Merge main** in the branch's popover ([decision 120](0120-say-how-far-the-branch-is-from-main-and-make-its-menu-a-popover.md)) makes a merge commit as well, even for a branch with nothing of its own. Rebase onto main, beside it, fast-forwards such a branch.
- A pull that merges is unchanged. It still runs `git pull --no-rebase --ff`, which fast-forwards when it can.
