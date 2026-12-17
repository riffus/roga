# 195. Edit a remote, and say where each one is

Accepted on 2026-12-17. It adds what [decision 67](0067-add-and-remove-remotes-in-the-refs-panel.md) left for later, changing a remote's name and URLs, to the Remotes… menu that [decision 176](0176-a-row-in-history-for-every-busy-worktree-in-place-of-the-tabs.md) put at the foot of the refs card.

## Context

The Remotes… menu listed each remote by name. Its address was one level down, so telling `origin` from `upstream` meant opening each one. A remote could be added and removed, and that was all. Removing one and adding it again isn't a way to change it, because removing it also clears the settings of every branch that pushes or pulls there. So a repository that moved, or a remote with the wrong name, took the command line.

## Decision

**Each remote says where it is beside its name**, dimly, as a menu row's value. That's its host, as in `github.com` or `dev.azure.com`, without a prefix that only says how to get there: `www.`, `ssh.`, `altssh.` and `vs-ssh.`, so `ssh.dev.azure.com` is `dev.azure.com` and `ssh.github.com` is `github.com`. A prefix stays when nothing but the top-level domain would be left, as in `www.com`. A remote in a folder on this Mac, by its path or a `file://` URL, is the folder's own name, as in `parser.git`, or the name of the folder that holds it when the path ends in `.git`. A path that's only `.` or `..` shows as it is. The place comes from the URL itself, because once a URL is shown without its scheme, a relative path such as `team/parser` and a host's `example.com/parser` look alike. A remote that isn't configured any more still says `Configuration missing`.

**Edit… is in each remote's submenu**, under its address and above Remove…, and off while git is busy. It opens the dialog that adds a remote, titled `Edit origin`, with the remote's name, its first URL and its first push URL filled in, since git fetches from the first URL and pushes to the first push URL. The commands fill in as they're typed ([decision 29](0029-dialogs-that-say-what-happens-and-show-the-command.md)), and only what changed runs, in this order:

- `git remote rename origin upstream` for a new name. git takes the remote-tracking branches and the settings of the branches that use the remote along, and so does `remote.pushDefault`.
- `git remote set-url upstream <url>` for a new pull URL.
- `git remote set-url --push upstream <url>` for a new push URL, or `git config --unset-all remote.upstream.pushurl` for one that's emptied or made the same as the pull URL, so that pushes go to the pull URL.
- `git fetch upstream` when the pull URL changed, as adding a remote does, which shows its branches and says at once whether the URL works. If it doesn't, the change stays, and the dialog is titled `Changed upstream, but can't fetch from it`.

With nothing changed, the commands say `# Nothing to change yet` and Save stays off. Save also stays off for a name another remote has, one with a space or a hyphen at its start, and an empty name or pull URL, as Add does. What's done is `Renamed origin to upstream` for a new name alone, and otherwise `Changed upstream`.

**A user name and password saved in an http or https URL stay off the screen.** The field leaves them out, as the address does, because a token there is a secret. A field that isn't changed isn't set again, so they stay in the URL. The note says what changing it does: `Changing the pull URL drops the user name and password saved in it`, or `the user name` when there's no password. A problem with what's typed takes the note first. An ssh URL keeps its user, as `git@` in `git@github.com:a/b.git`, since that's no secret and ssh needs it to sign in.

**In a repository jj shares, jj renames the remote**, with `jj git remote rename`, and the dialog shows that command. Renamed by git, the remote's bookmarks would come back under the new name as new and untracked, and the bookmarks that tracked them wouldn't any more. jj renames git's remote-tracking branches and the branches' settings too. The URLs are git's settings, which jj reads, so git sets them.

## Consequences

- `RemoteDetails` has the place beside the address, from `RemoteAddress.place(_:)`, which the refs details load from the remotes' URLs.
- `RemoteEdit` works out what runs from the remote as it is and what's typed. The fields start as `RemoteAddress.editable(_:)` shows the URLs, so comparing with that is what tells a changed field from one that kept its credentials.
- The dialog reads the remote's URLs with `git config --get-all` when it opens, since the refs details keep only the address, without the credentials.
- A remote with several URLs or push URLs has only its first changed, as git's `set-url` does without the old URL. Emptying the push URL takes all of them away.
- After a rename, the next command can fail with the new name in place, so that refusal doesn't say that nothing changed.
- Renaming `origin` can change the remotes' colors, since `origin` takes the first one and the rest go from A to Z ([decision 134](0134-color-a-branch-by-the-remote-its-upstream-is-on.md)).
- The fetch after a new URL doesn't prune, as Roga's fetches don't, so the old URL's remote-tracking branches stay until they're deleted.
