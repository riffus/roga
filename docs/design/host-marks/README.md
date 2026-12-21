# Host marks and branch colors

Boards for showing a remote as its host's mark instead of a cloud, and giving a branch's badge the color of its line in the graph. They're at the bottom of the "Local, remote or both" page of the [Roga design canvas](https://claude.ai/artifact/4WQVua6gwKqSBoiRdf2FhX#artboard-Hm-Ink), since the canvas has no room for another page, and [`boards.py`](boards.py) draws every board, with the notes beside them in [`notes.json`](notes.json). A was picked on 20 December 2026, and so was pink for the default branch. The graph's lines have their branches' colors since [decision 199](../../decisions/0199-color-the-graphs-lines-by-branch.md), and the badges their lines' since [decision 200](../../decisions/0200-color-a-branch-by-its-line-and-put-clouds-in-ink.md), with the faint version for a branch that isn't pushed and the letter for a second remote. The hosts' marks are in the app since [decision 201](../../decisions/0201-show-a-remote-as-its-hosts-mark.md), except GitLab's and Azure DevOps's, which have a globe because neither company allows its logo in other companies' apps.

- **Today**, before decision 200: every badge takes its remote's color ([decision 134](../../decisions/0134-color-a-branch-by-the-remote-its-upstream-is-on.md)), so with one remote they're all sky.
- **A**, the one picked: a badge takes its line's color, and the host's mark is in ink.
- **B**: the mark takes the line's color too, which [GitHub's rules for its logo](https://brand.github.com/foundations/logo) don't allow.
- **The default branch's color**: by column as it was, always pink, which was picked, or always ink.
- **A branch that isn't pushed**: gray as today, a faint version of its color, a pale fill, or a dashed edge.
- **A mark for each host**: with a globe, a server, a folder and the cloud for remotes that aren't on a host Roga knows.
- **Two remotes on one host**: five ways to tell `origin` from `upstream` in a fork.

## The marks

The boards draw the hosts' logos from [`../icons/hosts/`](../icons/hosts/), where the app's come from, and GitLab's and Azure DevOps's from `marks/`, since the app doesn't have them. They belong to their owners, and decision 201 says what has to be cleared before a release. GitHub's is from Octicons, Bitbucket's from Material Design Icons, Azure DevOps's from Codicons, and GitLab's from an older version of Lucide.

## Regenerating the boards

It borrows the styles and icons from [`../branch-list/boards.py`](../branch-list/boards.py). Read `project/canvas.json` from the canvas into a folder first, so that the merge starts from what's live, then:

```bash
uv run docs/design/host-marks/boards.py --out <folder> --canvas <folder>/project/canvas.json
```

It writes the `Hm-*.dc.html` boards into `<folder>/project/` and replaces these boards and their notes in that `canvas.json`, leaving everything else alone. Publish those files to the canvas. [`../local-and-remote/boards.py`](../local-and-remote/README.md) replaces everything on the page, so run this again after it. `--contrast` prints how each color reads against its background.
