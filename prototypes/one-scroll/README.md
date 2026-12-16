# One scroll

This is a throwaway prototype of every changed file in one scroll, as layout A in [the Changes boards](../../docs/design/changes/README.md) has it. It isn't part of the app. It's here to answer one question: whether that can be as fast as the diff view Roga has, which shows one file at a time ([decision 9](../../docs/decisions/0009-diff-view-uses-textkit-1.md)).

**It can.** With all 12,914 files between Linux 6.0 and 6.1 in one scroll, a step of scrolling takes about 4 ms, where one file alone in today's view takes about 3.

## How it works

Every row of a diff is the same height and lines don't wrap. So each file's height comes from its patch alone, and so does where everything goes, before any text is built.

Each file's diff is the view Roga has today, `DiffTextController`, unchanged. Only the files in view have one, and it's only as tall as the part of the file in view. As the stack scrolls, it moves that view along and scrolls the text inside it by as much. A file of 44,642 rows then costs what it does on its own, and the line numbers, the hunks' headers and the hunks' buttons all work as they are. Five of these views were enough for the whole Linux diff.

One `git diff` prints every file's patch, and files are added as they arrive. The text of the files within two window heights is built in the background.

## What it measured

An Apple M3, a window of 800 by 840 points, and Linux 6.0 to 6.1: 12,914 files and 1.28 million rows. Each step is timed on the main thread from moving the text until the window has drawn, as `roga-bench diff` does. A frame at 120 Hz has 8.3 ms and one at 60 Hz has 16.7.

| | Every file in one scroll, files over 500 lines folded | The same, nothing folded | Today's view, the longest file alone | Today's view, every file in one text |
| --- | ---: | ---: | ---: | ---: |
| Scrolling at 6,000 points a second, median and 99th percentile | 3.9 ms, 7.2 ms | 3.8 ms, 6.5 ms | 2.8 ms, 5.7 ms | 5.1 ms, 7.5 ms |
| Scrolling at 40,000 points a second | 3.8 ms, 7.6 ms | 3.4 ms, 8.4 ms | 2.9 ms, 6.0 ms | 5.2 ms, 8.8 ms |
| Jumping to random places | 10.7 ms, 21.7 ms | 7.1 ms, 13.0 ms | 7.1 ms, 8.4 ms | 22.1 ms, 248.5 ms |
| Memory once it's loaded | 238 MB | 238 MB | 234 MB | 638 MB |
| Memory at the end | 450 MB | 474 MB | 180 MB | 614 MB |

In the first setup:

- The first files show after 0.2 seconds, and all 12,914 are there after 2.9, most of which is git printing them.
- Checking a file, which folds it, takes 7 ms, and 13 at most. Folding every file takes 11 ms.
- No file showed empty while scrolling, even at 200,000 points a second. After 26 of the 60 jumps, a file was empty in the first frame, for 31 ms at most.
- The longest file takes 0.7 seconds to show once it's opened, as it does today.

The stack is 22 million points tall with nothing folded. Near its end, what was on screen matched what the view had drawn, so positions that large lose nothing.

The raw output is in [results/](results/).

## What the app would have to add

- **Selecting across files.** Each file is a text of its own, so a selection stops at the file's end. Putting every file in one text would allow it, but that's the last column of the table, and folding a file or showing it side by side would mean changing that text.
- **Find in every file.** It has to search the patches, because most files' text isn't built.
- **Dragging a selection past the edge** has to scroll the stack. Today it would scroll the text inside the file's own view.
- **Scrolls that start over a file's text** have to go to the stack when they're up or down. The prototype does that with an event monitor, and the app can do it in the diff view's own scroll view.
- **The sideways scroller** covers a file's last line for a moment when the file comes into view.
- **VoiceOver** only hears about the files in view.
- **Long files could show sooner.** Nearly all of those 0.7 seconds go into laying out the whole text to learn its height, which the stack already knows.

Side by side, a file that's partly staged, and the view inside Roga's SwiftUI window weren't tested. Neither was scrolling by hand, only steps that the benchmark made.

## Running it

It needs a repository and two revisions. This opens a window on Roga's own last 40 commits:

```bash
swift run -c release --package-path prototypes/one-scroll one-scroll --repo . --from HEAD~40 --to HEAD
```

Click a file's row to fold it and its check to stage it, which folds it too. Nothing is really staged. ⌘[ folds every file and ⌘] opens them.

Add `--bench` to measure it instead, which takes about a minute with the window on screen. `--view one-file` and `--view one-text` measure today's view, and `--fold-over 0` folds nothing. `--shots <folder>` saves pictures of the window and checks where scrolls go.

`Sources/GitCore`, `Sources/ThemeUI` and `Sources/DiffUI` are links to RogaKit's sources.
