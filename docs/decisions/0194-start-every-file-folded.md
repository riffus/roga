# 194. Start every file folded

Accepted on 2026-12-17. It changes which files start folded in [decision 189](0189-show-every-changed-file-in-one-scroll-under-the-message.md).

## Context

Decision 189 opened every file's diff in the scroll, except files that are staged, deleted or change more than 500 lines. Fold Every File folded them all, and since 0.0.21 the files of whatever is selected next start folded too, until Open Every File is pressed. With every diff open, a commit with many files is a long scroll, and its files can't be seen together.

## Decision

**Every file starts folded** for someone who hasn't pressed Fold Every File or Open Every File. A click on a file's row opens it, for the commit it's in.

**Open Every File still lasts.** Once it's pressed, files start as decision 189 had them, with staged, deleted and very long files folded, until Fold Every File is pressed again. Someone who already pressed either button keeps what they chose.

**In a file's history, that file still opens**, and the others start folded.

## Consequences

- It's the setting that Fold Every File already writes, so nothing moves. Only the value for someone who never pressed either button changed, from open to folded.
- A commit with one file shows that file's row, and its diff only once the row is clicked.
- The tests give each model settings of its own with every file open, so that what they check doesn't depend on the Mac's own setting. One test checks that files start folded when nothing is set.
