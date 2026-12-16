# /// script
# requires-python = ">=3.11"
# dependencies = ["click>=8.1"]
# ///
"""Draws the Changes page's boards for Roga's design canvas.

One scroll of files and their diffs, the way the Claude and Codex apps show
changes, with a check that stages, and three places for the commit message to
go once it leaves the graph.

    uv run docs/design/changes/boards.py --out /path/to/root --canvas /path/to/root/project/canvas.json

The window around the pane comes from the Workspace boards, and the files come
from tideline.py, which works out the hunks, the counts and the line numbers.
Every window is 1440 by 900 and every row has its real height in points.
"""

from __future__ import annotations

import importlib.util
import json
import re
import sys
from itertools import zip_longest
from pathlib import Path

import click

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


wk = _load("workspace_boards", HERE.parent / "workspace" / "boards.py")
td = _load("tideline", HERE / "tideline.py")

PAGE_ID = "changes"
PAGE_NAME = "Changes"
W, H = wk.W, wk.H
GRAPH = 500          # the graph in A and B, as today
NARROW = 340         # the graph in C
esc, icon, ib, mark, Board = wk.esc, wk.icon, wk.ib, wk.mark, wk.Board

# Lucide icons the app doesn't have yet. If one of these boards is built, they
# go through docs/design/icons like the others.
wk._icon_cache.update({
    "columns-2": '<rect width="18" height="18" x="3" y="3" rx="2"></rect><path d="M12 3v18"></path>',
    "chevrons-down-up": '<path d="m7 20 5-5 5 5"></path><path d="m7 4 5 5 5-5"></path>',
})

SUBJECT = "Stop retrying a feed after five failures"
BODY = "A feed that kept failing held its slot in the queue for good."
STAGED = {"backoff", "stale"}


# ---------------------------------------------------------------- styles

CSS = r"""
.w{--cwa:rgba(96,138,0,.28);--cwd:rgba(205,23,85,.2);--fh:#f5f5f5;--hatch:rgba(0,0,0,.07);--gap:#fafafa}
.w.dk{--cwa:rgba(166,226,46,.26);--cwd:rgba(252,88,132,.3);--fh:#2b2b2b;--hatch:rgba(255,255,255,.07);--gap:#262626}
.pane{flex:1;min-width:0;min-height:0;display:flex;flex-direction:column;position:relative;background:var(--bg);overflow:hidden}
.pane.bl{border-left:1px solid var(--line)}
.files{flex:1;min-height:0;overflow:hidden;position:relative}
.w .bx{width:16px;height:16px;border-radius:5px;border:1.5px solid var(--edge);display:grid;place-items:center;flex:none;color:var(--bg);background:var(--bg)}
.w .bx.on,.w .bx.part{background:var(--tx);border-color:var(--tx)}
.w .bx svg.i{width:11px;height:11px;stroke-width:3.2}
.w .bx.no{border-style:dashed;background:none}
.tb{height:40px;flex:none;display:flex;align-items:center;gap:3px;padding:0 7px 0 13px;border-bottom:1px solid var(--line);white-space:nowrap;min-width:0;background:var(--bg)}
.tb .tl{margin-left:4px}
.tb.nob .tl{margin-left:-8px}
.tb .vs{margin:0 8px 0 4px}
.w .ib.n.on{background:var(--rsel);color:var(--tx)}
.mcard{margin:10px 10px 9px;border:1px solid var(--dedge);border-radius:12px;background:var(--bg);flex:none}
.mcard .txt{min-height:66px;padding:11px 13px 4px}
.mcard .tools{height:40px}
.foot{flex:none;padding:8px 10px 10px;background:var(--bg)}
.foot .card{box-shadow:none}
.mbar{height:46px;flex:none;display:flex;align-items:center;gap:8px;padding:0 8px 0 10px;border-bottom:1px solid var(--line);white-space:nowrap;min-width:0}
.w .mf{flex:1;min-width:0;display:flex;align-items:center;gap:9px;height:30px;padding:0 5px 0 11px;border-radius:8px;background:var(--card)}
.w .draft{height:36px;width:100%;flex:none;display:flex;align-items:center;gap:8px;padding:0 12px 0 14px;background:var(--fh);border-bottom:1px solid var(--line);white-space:nowrap;font-size:12.5px}
.chead{flex:none;padding:12px 13px 12px;border-bottom:1px solid var(--line);display:flex;flex-direction:column;gap:4px}
.chead .ti{font-weight:600;font-size:14px;line-height:19px}
.chead .me{display:flex;align-items:center;gap:7px;color:var(--tx2);font-size:12.5px;white-space:nowrap;min-width:0}
.gh.top{border-top:1px solid var(--line)}
.gh.line{border-bottom:1px solid var(--line)}

.fb{position:relative}
.fhd{display:flex;align-items:center;gap:9px;height:36px;padding:0 7px 0 13px;background:var(--fh);border-bottom:1px solid var(--line);white-space:nowrap;min-width:0;position:relative;z-index:2}
.fhd.ln{background:var(--bg)}
.w .fnm{display:flex;align-items:center;gap:8px;min-width:0;flex:1;height:100%}
.fnm .fl{width:auto}
.fnm>svg.i{color:var(--tx2)}
.fnm .fn{font-weight:500}
.cn{display:flex;gap:6px;font-size:12px;font-variant-numeric:tabular-nums;flex:none}
.code{font:12px/19px ui-monospace,"SF Mono",Menlo,monospace;border-bottom:1px solid var(--line);padding:0}
.hun{position:relative}
.ul{display:grid;grid-template-columns:4px 34px 34px minmax(0,1fr);height:19px;white-space:pre}
.ul>span{color:var(--tx3);text-align:right;padding-right:7px;font-size:11px}
.ul i,.ha i{display:block}
.ul code,.ha code{font:inherit;overflow:hidden;padding-left:7px}
.ul.a,.ha.a{background:var(--addb)}.ul.a i,.ha.a i{background:var(--add)}
.ul.d,.ha.d{background:var(--delb)}.ul.d i,.ha.d i{background:repeating-linear-gradient(-45deg,var(--del) 0 1.5px,transparent 1.5px 3.5px)}
.sl{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);height:19px;white-space:pre}
.ha{display:grid;grid-template-columns:4px 34px minmax(0,1fr);min-width:0;overflow:hidden}
.ha+.ha{border-left:1px solid var(--line)}
.ha>span{color:var(--tx3);text-align:right;padding-right:7px;font-size:11px}
.ha.x{background:repeating-linear-gradient(-45deg,var(--hatch) 0 1px,transparent 1px 6px)}
.cw{border-radius:3px}.a .cw{background:var(--cwa)}.d .cw{background:var(--cwd)}
.w .gap{display:flex;align-items:center;gap:8px;width:100%;height:28px;padding:0 13px;font:12px/1 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;color:var(--tx2);background:var(--gap);white-space:nowrap;min-width:0}
.gap svg.i{width:13px;height:13px;stroke-width:2}
.gap .ctx{font:11.5px ui-monospace,"SF Mono",Menlo,monospace;color:var(--tx2);margin-left:6px}
.w .shk{display:flex;align-items:center;gap:8px;width:100%;height:28px;padding:0 13px;font:12px/1 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;color:var(--tx2);background:var(--bg);white-space:nowrap}
.hbs{position:absolute;right:8px;top:-25px;display:flex;gap:2px;z-index:3}
.hbs.in{top:3px;border-radius:7px;background:var(--bg);box-shadow:0 0 0 1px var(--line)}
.w .hbs .pw{height:22px;padding:0 7px;border-radius:6px;font:12px/1 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif}
.tree .fr{height:26px}
.tree .fr .bx{width:15px;height:15px}
.tree .fo{display:flex;align-items:center;gap:7px;height:26px;padding:0 13px;color:var(--tx2)}
.strip.low{border-radius:0}
.rail .hr{padding:0}
"""


# ---------------------------------------------------------------- the diff


def box(state: str, label: str = "Stage") -> str:
    """The check: nothing, everything or some of a file, or of all of them."""
    inner = {"on": icon("check"), "part": icon("minus")}.get(state, "")
    return f'<button class="bx {state}" type="button" aria-label="{esc(label)}">{inner}</button>'


def words(line) -> str:
    if not line.words:
        return esc(line.text) or " "
    out, at = [], 0
    for s, e in line.words:
        out.append(esc(line.text[at:s]))
        out.append(f'<span class="cw">{esc(line.text[s:e])}</span>')
        at = e
    return "".join(out) + esc(line.text[at:])


KIND = {" ": "", "+": " a", "-": " d"}


def unified(lines) -> list[str]:
    return [f'<div class="ul{KIND[l.kind]}"><i></i><span>{l.old or ""}</span><span>{l.new or ""}</span><code>{words(l)}</code></div>' for l in lines]


def pairs(lines) -> list[tuple]:
    out, gone, came = [], [], []

    def flush() -> None:
        out.extend(zip_longest(gone, came))
        gone.clear()
        came.clear()
    for l in lines:
        if l.kind == "-":
            gone.append(l)
        elif l.kind == "+":
            came.append(l)
        else:
            flush()
            out.append((l, l))
    flush()
    return out


def side_by_side(lines) -> list[str]:
    def half(l, old: bool) -> str:
        if l is None:
            return '<div class="ha x"></div>'
        return f'<div class="ha{KIND[l.kind]}"><i></i><span>{l.old if old else l.new}</span><code>{words(l)}</code></div>'
    return [f'<div class="sl">{half(a, True)}{half(b, False)}</div>' for a, b in pairs(lines)]


GAP_ICON = {"top": "chevron-up", "middle": "chevrons-up-down", "end": "chevron-down"}


def gap(g) -> str:
    n = len(g.lines)
    ctx = f'<span class="ctx cut">{esc(g.context)}</span>' if g.context else ""
    return f'<button class="gap" type="button">{icon(GAP_ICON[g.place])}<span>{n} unmodified lines</span>{ctx}</button>'


HUNK_BUTTONS = '<div class="hbs"><button class="pw red" type="button">Discard Hunk</button><button class="pw" type="button">Stage Hunk</button></div>'


def staged_hunk(h) -> str:
    return (f'<div class="shk">{box("on", "Unstage Hunk")}<span>Staged</span><span class="num">lines {h.span}</span><span class="cn"><span class="plus">+{h.plus}</span>'
            f'<span class="minus">−{h.minus}</span></span><span class="sp"></span>{icon("chevron-right", "xs")}</div>')


def code(f, split: bool = False, hover: int | None = None, staged: tuple = (), skip: int = 0, end: bool = True) -> str:
    draw = side_by_side if split else unified
    out: list[str] = []
    for p in f.parts:
        if isinstance(p, td.Gap):
            if p.place != "end" or end:
                out.append(gap(p))
        elif p.index in staged:
            out.append(staged_hunk(p))
        else:
            rows = draw(p.lines)
            if skip:
                rows, skip = rows[skip:], 0
                out = []
            out.append(f'<div class="hun">{"".join(rows)}{HUNK_BUTTONS if p.index == hover else ""}</div>')
    return f'<div class="code">{"".join(out)}</div>'


def file_head(f, check: str | None, is_open: bool, right: bool = False, plain: bool = False, tail: str = "", extra: str = "") -> str:
    """A file's row in the scroll. `check` is the box's state, or None where
    there's nothing to stage."""
    counts = f'<span class="cn"><span class="plus">+{f.plus:,}</span>' + (f'<span class="minus">−{f.minus:,}</span>' if f.minus else "") + "</span>"
    bx = box(check, f"Stage {f.name}") if check is not None else ""
    name = (f'<button class="fnm" type="button">{icon("chevron-down" if is_open else "chevron-right", "xs")}<span class="fl l{f.letter}">{f.letter}</span>'
            f'<span class="fn cut">{esc(f.name)}</span><span class="ff cut">{esc(f.folder)}</span>{extra}</button>')
    left, after = ("", bx) if right else (bx, "")
    return f'<div class="fhd{" ln" if plain else ""}">{left}{name}{tail}{counts}{after}{ib("ellipsis", "More for this file", "n")}</div>'


def block(f, check: str | None, is_open: bool | None = None, right: bool = False, plain: bool = False, **kw) -> str:
    is_open = (check != "on") if is_open is None else is_open
    return f'<div class="fb">{file_head(f, check, is_open, right, plain)}{code(f, **kw) if is_open else ""}</div>'


# ---------------------------------------------------------------- the pane's parts


def tally(files, n: bool = True) -> str:
    plus, minus = td.totals(files)
    words_ = f"{len(files)} files" if n else ""
    return f'{words_}<span class="plus num">+{plus}</span><span class="minus num">−{minus}</span>'


SPACE = '<span class="sp"></span>'


def toolbar(files, check: str | None, split: bool = False, mid: str = "", tree: bool = False, more: bool = True) -> str:
    icons = (ib("columns-2", "Side by side", "n on" if split else "n") + ib("chevrons-down-up", "Fold every file", "n") + ib("search", "Find in the changes", "n") + ib("maximize-2", "Expand", "n")
             + ib("ellipsis", "Stash, discard and more", "n"))
    if not more:
        icons = ib("columns-2", "Side by side", "n on" if split else "n") + ib("ellipsis", "More", "n")
    bx = box(check, "Stage All") if check is not None else ""
    return (f'<div class="tb{"" if bx else " nob"}">{bx}<button class="tl{" on" if tree else ""}" type="button" aria-label="Files">{tally(files)}{icon("chevron-down", "xxs")}</button>'
            f'{mid or SPACE}{icons}</div>')


def go(words_: str = "Commit 2 Files", off: bool = False) -> str:
    return (f'<span class="go{" off" if off else ""}"><button type="button">{words_}</button>'
            f'<button class="cv" type="button" aria-label="More ways to commit">{icon("chevron-down", "xxs")}</button></span>')


def describe(short: bool = False) -> str:
    return f'<button class="tl" type="button" aria-label="Describe the changes">{icon("claude", "s")}{"" if short else "Describe"}{icon("chevron-down", "xxs")}</button>'


MODE = f'<button class="tl" type="button">New commit{icon("chevron-down", "xxs")}</button>'
SHIELD = f'<button class="tl ic" type="button" aria-label="Signed with SSH">{icon("shield", "s")}</button>'
TEXT = f'<div class="txt"><div class="sj"><span>{SUBJECT}</span><span class="n">{len(SUBJECT)}</span></div><div class="bd" style="margin-top:6px">{BODY}</div></div>'


def message_card() -> str:
    """A and C's message, without the count, which the row under it has."""
    return f'<div class="mcard">{TEXT}<div class="tools">{MODE}{describe()}{SHIELD}<span class="sp"></span>{go()}</div></div>'


def lane_ring() -> str:
    return '<svg width="10" height="10" viewBox="0 0 10 10" aria-hidden="true" style="flex:none"><circle cx="5" cy="5" r="3.9" style="fill:none;stroke:var(--l2);stroke-width:1.7"></circle></svg>'


def draft_bar() -> str:
    return (f'<button class="draft" type="button">{lane_ring()}<span class="m">{len(td.FEED)} uncommitted files</span><span class="mu fade" style="flex:1 1 0">{SUBJECT}</span>{icon("chevron-down", "s")}</button>')


def commit_head() -> str:
    return ('<div class="chead"><div class="ti">Fix high water times for stations across the date line</div>'
            '<div class="me"><span>Theo Castellano</span><span>·</span><span>Nov 27 at 3:40 PM</span><span>·</span><span class="mono" style="font-size:11.5px">a1daa3a4</span>'
            + ib("copy", "Copy the hash", "n").replace('class="ib n"', 'class="ib n" style="width:20px;height:20px;margin:-2px 0"').replace('class="i "', 'class="i s"') + "</div></div>")


def strip(low: bool = False, words_: str = "1 ahead of origin", agent: bool = True) -> str:
    d = wk.Dock(words=words_, agent="Run the feed tests" if agent else "")
    out = wk.strip(d)
    return out.replace('class="strip"', 'class="strip low"') if low else out


def composer(d_open: bool, count: bool = True) -> str:
    """The composer as it is now. B leaves out the count, which its top row has."""
    if not d_open:
        lip = (f'<div class="lip">{lane_ring()}<span class="m">{len(td.FEED)} uncommitted files</span><span class="mu fade" style="flex:1 1 0">{SUBJECT}</span>'
               f'<button class="ib n" type="button" aria-label="Open the message">{icon("chevron-up", "s")}</button></div>')
        return f'{lip}<div class="card only">{strip()}</div>'
    lead = MODE
    if count:
        lead = f'<button class="tl" type="button">{tally(td.FEED)}{icon("chevron-down", "xxs")}</button>' + MODE.replace("New commit", "New")
    return f'<div class="card">{TEXT}<div class="tools">{lead}{describe()}{SHIELD}<span class="sp"></span>{go()}</div>{strip()}</div>'


# ---------------------------------------------------------------- the window around it


def live_rows() -> list:
    """Worktrees as decision 181 has them: how much is uncommitted, then the agent."""
    rows = wk.history_rows(True)
    say = {
        "w-feed": (len(td.FEED), "work", "Run the feed tests", "3 min"),
        "w-off": (1, "wait", "Approval required: Download the home region's tiles", "2 min"),
        "w-rate": (2, "work", "Run the rate limit tests", "6 min"),
        "w-storm": (0, "done", "The morning digest is done and its tests pass", "11 min"),
    }
    for r in rows:
        if r.id not in say:
            r.badges = r.badges.replace(icon("folder-git-2", "xxs"), "")
            continue
        n, kind, what, ago = say[r.id]
        cls = {"work": "shim", "wait": "warn", "done": "mu"}[kind]
        lead = f'<span class="mu" style="flex:none">{n} uncommitted file{"s" if n > 1 else ""}</span><span class="vs" style="margin:0 3px"></span>' if n else ""
        r.live = f'{lead}{mark(kind)}<span class="fade {cls}" style="flex:1 1 0">{esc(what)}</span><span class="mu num" style="font-size:12px;width:40px;text-align:right;flex:none">{ago}</span>'
    return rows


def title_row(branch: bool = False) -> str:
    chip = lambda mk, t: f'<button class="tab" type="button" style="gap:6px">{mk}{t}</button>'
    ref = ""
    if branch:
        ref = (f'<button class="tab" type="button" style="gap:6px">{icon("git-branch", "xs")}feed-retries{icon("chevron-down", "xs")}</button>'
               f'<button class="sync act" type="button" aria-label="Push 1 commit">↑1</button>{ib("fetch", "Fetch from origin")}<span class="vs"></span>')
    return (f'<div class="trow"><button class="tab" type="button" style="font-weight:600">{icon("folder-git-2")}tideline{icon("chevron-down", "xs")}</button><span class="vs"></span>{ref}'
            + chip(mark("wait"), '<span class="warn">1 needs approval</span>') + chip(mark("work"), "2 working") + chip(mark("done"), "1 finished")
            + '<span class="sp"></span>' + ib("arrow-up-down", "Order of history") + ib("user", "Who commits go out as") + ib("search", "Go to a branch, tag or stash") + "</div>")


SIDEBAR = wk.sidebar("feed-retries").replace('<span class="cnt">3</span>', f'<span class="cnt">{len(td.FEED)}</span>', 1)
SEL = {True: "w-feed", False: "f"}


def graph(uncommitted: bool, width: int, foot: str = "") -> str:
    return (f'<div class="mid" style="flex:none;width:{width}px"><div class="hist grow">{wk.history(live_rows(), SEL[uncommitted], False, 32)}</div>{foot}</div>')


def frame(title: str, left: str, pane: str) -> str:
    return (SIDEBAR + f'<div class="main">{title}<div style="flex:1;min-height:0;display:flex">{left}<div class="pane bl">{pane}</div></div></div>')


def plain(file: str, title: str, body: str, w: int, h: int, note: str, dark: bool = False) -> "Board":
    script = wk.PLAIN_SCRIPT if not dark else wk.PLAIN_SCRIPT.replace("this.props.dark ?", "(this.props.dark ?? true) ?")
    return Board(file, title, w, h, wk.page(title, body, w, h, script, CSS, dark=dark), note=note)


def window(file: str, title: str, inner: str, note: str, dark: bool = False) -> "Board":
    return plain(file, title, f'<div class="w {{{{theme}}}}"><div class="win" style="width:{W}px;height:{H}px">{inner}</div></div>', W, H, note, dark)


# ---------------------------------------------------------------- the three layouts

UNCOMMITTED = td.FEED
COMMITTED = td.TIDES


def files_in_place(right: bool = False, plain_heads: bool = False, split: bool = False) -> str:
    return "".join(block(f, "on" if f.key in STAGED else "", right=right, plain=plain_heads, split=split) for f in UNCOMMITTED)


def files_of_commit(plain_heads: bool = False, split: bool = False) -> str:
    return "".join(block(f, None, True, plain=plain_heads, split=split) for f in COMMITTED)


def group(title: str, files, edge: str, *buttons: tuple[str, str]) -> str:
    plus, minus = td.totals(files)
    bs = "".join(f'<button class="pw {cls}" type="button" style="height:22px;padding:0 6px">{esc(t)}</button>' for t, cls in buttons)
    return (f'<div class="gh {edge}"><span class="gt">{title}</span><span class="mu">{len(files)}</span><span class="plus num">+{plus}</span><span class="minus num">−{minus}</span>'
            f'<span class="sp"></span>{bs}</div>')


def board_today() -> "Board":
    def row(f, sel: bool = False) -> str:
        return wk.file_row(f.letter, f.name, f.folder, f.plus, f.minus, sel)
    by = {f.key: f for f in UNCOMMITTED}
    loose, staged = [by["ingest"], by["itest"]], [by["backoff"], by["stale"]]
    files = (group("Unstaged", loose, "", ("Discard All…", "red"), ("Stage All", "")) + row(by["ingest"], True) + row(by["itest"])
             + group("Staged", staged, "", ("Unstage All", "")) + row(by["backoff"]) + row(by["stale"]))
    f = by["ingest"]
    head = ('<div class="ph top"><span class="cut"><span class="mu">src/feeds/</span><span class="m">ingest.ts</span></span><span class="sp"></span><button class="pw red" type="button">Discard File</button>'
            '<button class="pw" type="button">Stage File</button>' + ib("file-text", "Show the whole file") + ib("search", "Find in diff") + ib("maximize-2", "Maximize") + "</div>")
    hunks = "".join(f'<div class="hk">@@ −20,16 +20,20 @@</div>{"".join(unified(h.lines))}' for h in f.hunks)
    pane = (f'<div class="ph"><span class="ttl">Uncommitted Changes</span><span class="sp"></span>{ib("archive", "Stash Changes")}{ib("search", "Filter files")}{ib("list-tree", "Show as a tree")}</div>'
            f'<div style="flex:none;height:212px;overflow:hidden">{files}</div>{head}<div class="diff">{hunks}</div>')
    dock = f'<div class="under" style="height:214px"></div><div class="dock" style="left:12px;right:12px">{composer(True)}</div>'
    left = (f'<div class="mid" style="flex:none;width:{GRAPH}px"><div class="hist grow">{wk.history(live_rows(), "w-feed", False, 32)}{dock}</div></div>')
    return window("Ch-Today.dc.html", "Today", frame(title_row(), left, pane),
                  "Today, as decisions 175 to 181 left it. The message floats over the graph, a pane away from the files it's about. The files are listed over a diff that shows one of them, so going through a change means clicking down a list.")


def board_a(uncommitted: bool) -> "Board":
    if uncommitted:
        pane = message_card() + toolbar(UNCOMMITTED, "part") .replace('class="tb"', 'class="tb" style="border-top:1px solid var(--line)"') + f'<div class="files">{files_in_place()}</div>'
        return window("Ch-A-Top.dc.html", "A · The message on top (the one I'd pick)", frame(title_row(True), graph(True, GRAPH), pane),
                      "The pane reads like a commit: the message, then its files. A check stages a file and folds it, and the file stays where it is. The box beside “4 files” stages or unstages everything. The branch, Push and Fetch are about the graph rather than the changes, so they move to the title row, which is mostly empty today. Nothing floats over the graph any more, so six more rows of history show.")
    pane = draft_bar() + commit_head() + toolbar(COMMITTED, None) + f'<div class="files">{files_of_commit()}</div>'
    return window("Ch-A-Commit.dc.html", "A · With a commit selected", frame(title_row(True), graph(False, GRAPH), pane),
                  "The message folds to one bar that says what's waiting, and a click on it goes back. Under it, the commit's own message is where you'd have written yours. A commit's files have no checks, since there's nothing to stage.")


def board_b(uncommitted: bool) -> "Board":
    by = {f.key: f for f in UNCOMMITTED}
    if uncommitted:
        loose, staged = [by["ingest"], by["itest"]], [by["backoff"], by["stale"]]
        tb = toolbar(UNCOMMITTED, None)
        pane = (tb + group("Unstaged", loose, "line", ("Discard All…", "red"), ("Stage All", "")) + f'<div class="files">{"".join(block(f, "") for f in loose)}</div>'
                + group("Staged", staged, "top line", ("Unstage All", "")) + "".join(block(f, "on") for f in staged) + f'<div class="foot">{composer(True, count=False)}</div>')
        return window("Ch-B-Foot.dc.html", "B · The message at the foot", frame(title_row(), graph(True, GRAPH), pane),
                      "The least change. Today's message box moves across with its branch strip, and the Unstaged and Staged lists stay. Checking a file drops it into the pile right over the message. You read first and write last, which is the order you work in. The cost is height: the pile and the box take 280 points off the diff, and a file moves away from the one you were comparing it with.")
    pane = commit_head() + toolbar(COMMITTED, None) + f'<div class="files">{files_of_commit()}</div><div class="foot">{composer(False)}</div>'
    return window("Ch-B-Commit.dc.html", "B · With a commit selected", frame(title_row(), graph(False, GRAPH), pane),
                  "The box folds exactly as it does now, only under the diff. The strip keeps the branch, its agent and Push on the same pixels.")


def board_c(uncommitted: bool) -> "Board":
    foot = strip(True, agent=False)
    if uncommitted:
        bar = (f'<div class="mbar"><button class="mf" type="button"><span class="m cut" style="flex:1">{SUBJECT}</span><span class="mu num" style="font-size:11px">{len(SUBJECT)}</span>'
               f'</button>{describe(True)}{go()}</div>')
        pane = bar + toolbar(UNCOMMITTED, None, split=True) + f'<div class="files">{files_in_place(True, True, True)}</div>'
        return window("Ch-C-Bar.dc.html", "C · The message as one bar, and a wide diff", frame(title_row(), graph(True, NARROW, foot), pane),
                      "The closest to Claude and Codex. The message is always the small bar, and opens to the full box over the files when you click it. The graph gives 160 points to the pane, which fits side by side with the sidebar open, at about 50 columns a side. The check is on the right, as in those apps. The graph pays for it: at 340 points a subject is cut to a few words.")
    bar = ('<div class="mbar" style="padding-left:13px"><span class="b cut">Fix high water times for stations across the date line</span><span class="mono mu" style="font-size:11.5px">a1daa3a4</span>'
           f'<span class="sp"></span>{ib("chevron-down", "Show the whole message", "n")}<button class="tl on" type="button">{lane_ring()}{len(td.FEED)} uncommitted files</button></div>')
    pane = bar + toolbar(COMMITTED, None, split=True) + f'<div class="files">{files_of_commit(True, True)}</div>'
    return window("Ch-C-Commit.dc.html", "C · With a commit selected", frame(title_row(), graph(False, NARROW, foot), pane),
                  "The commit's message takes the same bar, and the way back to your changes is where Commit was.")


# ---------------------------------------------------------------- A, up close

PANE = W - wk.SIDE - GRAPH


def pane_board(file: str, title: str, inner: str, h: int, note: str) -> "Board":
    return plain(file, title, f'<div class="w {{{{theme}}}}"><div class="win" style="width:{PANE}px;height:{h}px"><div class="pane">{inner}</div></div></div>', PANE, h, note)


def board_scrolled() -> "Board":
    by = {f.key: f for f in UNCOMMITTED}
    mid = f'<span class="vs"></span><span class="m fade" style="flex:1 1 0">{SUBJECT}</span>{go()}<span style="width:3px"></span>'
    files = (block(by["ingest"], "", skip=6, hover=None) + block(by["stale"], "on") + block(by["itest"], ""))
    pane = toolbar(UNCOMMITTED, "part", mid=mid, more=False) + f'<div class="files">{files}</div>'
    return pane_board("Ch-A-Scrolled.dc.html", "A · Scrolled down", pane, 760,
                      "This is the small bar. Once the message scrolls out of view, its first line and Commit join the row with the file count, which stays at the top. A click on the line goes back up with the cursor in the message. The file you're in keeps its header in view under that.")


def board_tree() -> "Board":
    def leaf(f, sel: bool = False) -> str:
        return (f'<div class="fr{" sel" if sel else ""}" style="padding-left:24px">{box("on" if f.key in STAGED else "", "Stage " + f.name)}<span class="fl l{f.letter}">{f.letter}</span><span class="fn cut">{f.name}</span>'
                f'<span class="lc"><span class="plus">+{f.plus}</span><span class="minus">−{f.minus}</span></span></div>')
    by = {f.key: f for f in UNCOMMITTED}
    folder = lambda name: f'<div class="fo">{icon("chevron-down", "xs")}<span>{name}</span></div>'
    field = (f'<div class="fld" style="height:40px;padding:0 6px 0 13px">{icon("search")}<span>Filter files</span><span class="sp"></span>{ib("list-tree", "Show as a tree", "n on")}</div>')
    tree = (f'<div class="pop tree" style="left:30px;top:170px;width:340px;padding-bottom:7px">{field}<div style="height:5px"></div>{folder("src/feeds")}{leaf(by["backoff"])}{leaf(by["ingest"], True)}'
            f'{folder("src/status")}{leaf(by["stale"])}{folder("tests")}{leaf(by["itest"])}</div>')
    tb = toolbar(UNCOMMITTED, "part", tree=True).replace('class="tb"', 'class="tb" style="border-top:1px solid var(--line)"')
    pane = message_card() + tb + f'<div class="files">{files_in_place()}</div>' + tree
    return pane_board("Ch-A-Tree.dc.html", "A · The file tree, when you ask for it", pane, 760,
                      "A click on the count opens the files in a card, as a tree or a flat list, with the same checks. Clicking a file scrolls to it and leaves the card open, the way the refs card works. Typing filters, and Return goes to the first match.")


def board_wide() -> "Board":
    rows = live_rows()
    for r in rows:
        r.subject = r.badges = r.ago = ""
        if r.live:
            r.live = " "
    rail = f'<div class="mid rail" style="flex:none;width:72px"><div class="hist grow">{wk.history(rows, "w-feed", False, 32)}</div></div>'
    by = {f.key: f for f in UNCOMMITTED}
    mid = f'<span class="vs"></span><span class="m fade" style="flex:1 1 0">{SUBJECT}</span>{describe()}{go()}<span class="vs" style="margin:0 4px 0 8px"></span>'
    files = block(by["backoff"], "", split=True) + block(by["ingest"], "", split=True) + block(by["stale"], "on", split=True) + block(by["itest"], "", split=True)
    tb = toolbar(UNCOMMITTED, "part", split=True, mid=mid).replace(icon("maximize-2"), icon("minimize-2")).replace('aria-label="Expand"', 'aria-label="Show history"').replace("Commit 2 Files", "Commit 1 File")
    return window("Ch-A-Wide.dc.html", "A · Expanded, side by side, in the dark", frame(title_row(True), rail, tb + f'<div class="files">{files}</div>'),
                  "Expand folds the graph to its lanes rather than covering it, so you can still step through commits while you read. At 1088 points each side has room for about 70 columns. Today's Maximize goes back to the old layout instead, and this would replace it.", dark=True)


def board_rows() -> "Board":
    by = {f.key: f for f in UNCOMMITTED}
    cell = lambda title, note, inner: (f'<div style="margin-bottom:24px"><div class="cap">{title}{f" <i>· {note}</i>" if note else ""}</div>'
                                       f'<div class="pane" style="flex:none;border-radius:8px;box-shadow:0 0 0 1px var(--line)">{inner}</div></div>')

    class Fake:
        def __init__(self, letter, name, folder, plus, minus):
            self.letter, self.name, self.folder, self.plus, self.minus = letter, name, folder, plus, minus
    first = "".join(unified(by["itest"].hunks[1].lines[:6]))
    part = (file_head(by["itest"], "part", True) + f'<div class="code">{gap(by["itest"].parts[0])}{staged_hunk(by["itest"].hunks[0])}{gap(by["itest"].parts[2])}<div class="hun">{first}</div></div>')
    hov = (file_head(by["itest"], "", True) + f'<div class="code">{gap(by["itest"].parts[0])}<div class="hun">{"".join(unified(by["itest"].hunks[0].lines[:9]))}{HUNK_BUTTONS}</div></div>')
    conflict = file_head(Fake("!", "schedule.ts", "src/feeds", 9, 4), "no", False, tail='<span class="red" style="font-size:12px">2 conflicts</span><button class="pw run" type="button" style="height:22px">Resolve</button>').replace('class="fl l!"', 'class="fl red"')
    hover = file_head(by["ingest"], "", False, tail='<button class="pw red" type="button" style="height:24px">Discard File</button>')
    left = (cell("Not staged", "", file_head(by["ingest"], "", False)) + cell("Staged", "the check folds it", file_head(by["backoff"], "on", False))
            + cell("Partly staged", "a staged hunk folds to a line, and what's left stays open", part)
            + cell("The pointer on a file", "", hover))
    right = (cell("The pointer on a hunk", "its buttons come to the line above it", hov)
             + cell("Deleted", "folded until you ask", file_head(Fake("D", "legacy.ts", "src/feeds", 0, 118), "", False).replace('<span class="plus">+0</span>', "").replace('class="fl lD"', 'class="fl red"'))
             + cell("Long", "folded past 500 lines", file_head(Fake("M", "package-lock.json", "", 2310, 1988), "", False, extra='<span class="mu" style="font-size:12px">4,298 lines</span>'))
             + cell("In conflict", "can't be staged until it's resolved", conflict))
    w, h = 2 * 620 + 44 + 80, 612
    body = (f'<div class="w {{{{theme}}}}"><div class="sheet {{{{theme}}}}" style="width:{w}px;height:{h}px"><div style="display:flex;gap:44px"><div style="width:620px;flex:none">{left}</div>'
            f'<div style="width:620px;flex:none">{right}</div></div></div></div>')
    return plain("Ch-Rows.dc.html", "A file's row in every state", body, w, h,
                 "Partly staged is the one to think about, because agents cause it. When an agent edits a file you've already staged, the box goes to a dash and the file opens on only what's new. “unmodified lines” takes the place of git's @@ line, and a click shows them.")


# ---------------------------------------------------------------- try it

TRY_CSS = r"""
.scr{flex:1;min-height:0;overflow-y:auto;overflow-x:hidden;position:relative;overflow-anchor:none}
.tb.st{position:sticky;top:0;z-index:6}
.tb.st.up{border-top:1px solid var(--line)}
.scr .fhd{position:sticky;top:39px;z-index:3;border-top:1px solid var(--line);margin-top:-1px}
.foots .scr .fhd{top:71px}
.gh.st{position:sticky;top:40px;z-index:4;background:var(--bg)}
.pile{flex:none;max-height:38%;overflow-y:auto;border-top:1px solid var(--line)}
.pile .gh{position:sticky;top:0;background:var(--bg);z-index:4}
.hun .hbs{display:none!important;z-index:1}.hun:hover .hbs,.hun .hbs:focus-within{display:flex!important}
.w .hbs .pw:hover{background:rgba(127,127,127,.2)}.w .hbs.in .pw:hover{background:var(--card)}
.w .gap:hover{background:var(--fh);color:var(--tx)}
.w .fnm:hover .fn{text-decoration:underline;text-underline-offset:3px;text-decoration-color:var(--tx3)}
.w .bx:hover{border-color:var(--tx)}
.w .draft:hover{background:var(--sel)}
.w .f1{height:20px}.w .f2{height:36px;margin-top:4px}
.w .sjb{flex:1 1 0;min-width:0;height:28px;font-weight:500;border-radius:7px;padding:0 6px}
.w .sjb:hover{background:var(--hov)}
.gr{transition:width .22s cubic-bezier(.2,.8,.25,1)}
.gr.thin .s,.gr.thin .dt{opacity:0}
.gr .hr .s,.gr .hr .dt{transition:opacity .12s ease-out}
.card .fold,.lipw{overflow:hidden}
.blank{display:grid;place-items:center;flex:1;color:var(--tx2);padding:40px;text-align:center}
@media (prefers-reduced-motion:reduce){.gr,.gr .hr .s,.gr .hr .dt{transition:none}}
"""

TRY_JS = r"""
const DATA = __DATA__;
const COL = 12, X0 = 15, ROW = 28, CONTEXT = 3, SMALLEST = 4;
const HASHES = ['9f2c1ab0', '3d81e7c4', 'b60f52d9', '17ce94a3', 'e4a8306b'];
const HEAD = /^(export |async |function |class |describe)/;
const clone = (x) => JSON.parse(JSON.stringify(x));
const count = (lines, k, when) => lines.filter((l) => l.k === k && when(l)).length;
const any = () => true, isStaged = (l) => l.st, isLoose = (l) => !l.st;
const changed = (l) => l.k !== ' ';
const plain = (l) => ({ k: ' ', st: false, s: [[l.s.map((x) => x[0]).join(''), 0]] });

// Line numbers are worked out again after anything is committed or discarded.
const number = (lines) => { let o = 0, n = 0; return lines.map((l) => ({ ...l, o: l.k === '+' ? '' : ++o, n: l.k === '-' ? '' : ++n })); };
const without = (lines, hit, keep) => number(lines.flatMap((l) => !changed(l) || !hit(l) ? [l] : l.k === keep ? [plain(l)] : []));
const leftAfterCommit = (lines) => without(lines, isStaged, '+');
const onlyStaged = (lines) => without(lines, isLoose, '-');

const partsOf = (lines) => {
  const keep = lines.map(() => false);
  lines.forEach((l, i) => { if (changed(l)) for (let k = Math.max(0, i - CONTEXT); k <= Math.min(lines.length - 1, i + CONTEXT); k++) keep[k] = true; });
  for (let i = 0; i < lines.length;) { let j = i; while (j < lines.length && keep[j] === keep[i]) j++; if (!keep[i] && j - i < SMALLEST) keep.fill(true, i, j); i = j; }
  const out = [];
  for (let i = 0; i < lines.length;) {
    let j = i; while (j < lines.length && keep[j] === keep[i]) j++;
    const part = { hunk: keep[i], from: i, to: j, lines: lines.slice(i, j) };
    if (!part.hunk) {
      part.place = i === 0 ? 'top' : j === lines.length ? 'end' : 'middle';
      const text = (l) => l.s.map((x) => x[0]).join('');
      const named = lines.slice(j, j + CONTEXT).some((l) => HEAD.test(text(l)));
      const heads = j < lines.length && !named ? lines.slice(0, j).map(text).filter((t) => HEAD.test(t)) : [];
      part.ctx = heads[heads.length - 1] || '';
    }
    out.push(part); i = j;
  }
  return out;
};

const begin = () => ({
  sel: 'w-feed', files: clone(DATA.feed).map((f) => ({ ...f, open: !f.lines.filter(changed).every(isStaged), gaps: {} })), fold: {}, gaps: {},
  subject: DATA.subject, body: DATA.body, made: [], seq: 0, ahead: 1, origin: 'feed1', tip: 'feed2', pushing: false, writing: false, lip: null, pop: false, find: '', scrolled: false, wide: false, split: false,
});

class Component extends DCLogic {
  state = { theme: '', at: 'top', ...begin() };
  setScroller = (el) => { this.scroller = el; };
  setField = (el) => { this.field = el; };
  componentWillUnmount() { [this.t1, this.t2, this.t3].forEach(clearTimeout); }

  edit(key, change) { this.setState((s) => ({ files: s.files.map((f) => (f.key === key ? { ...f, ...change(f) } : f)), lip: null })); }
  stage(key, on) { this.edit(key, (f) => ({ lines: f.lines.map((l) => (changed(l) ? { ...l, st: on } : l)), open: !on, openS: false })); }
  stageAll(on) { this.setState((s) => ({ files: s.files.map((f) => ({ ...f, lines: f.lines.map((l) => (changed(l) ? { ...l, st: on } : l)), open: !on, openS: false })), lip: null })); }
  stageHunk(key, part, on) {
    this.edit(key, (f) => {
      const lines = f.lines.map((l, i) => (i >= part.from && i < part.to && changed(l) ? { ...l, st: on } : l));
      return { lines, open: !lines.filter(changed).every(isStaged) };
    });
  }
  discardHunk(key, part) {
    const back = clone(this.state.files);
    this.setState((s) => ({
      files: s.files.map((f) => { if (f.key !== key) return f; const hit = new Set(f.lines.slice(part.from, part.to)); return { ...f, lines: without(f.lines, (l) => hit.has(l), '-'), gaps: {} }; }).filter((f) => f.lines.some(changed)),
    }));
    this.say({ text: 'Discarded 1 hunk', hash: '', undo: () => this.setState({ files: back, lip: null }) });
  }
  say(lip) { clearTimeout(this.t3); this.setState({ lip }); this.t3 = setTimeout(() => this.setState({ lip: null }), 8000); }

  pick(id) { if (this.scroller) this.scroller.scrollTop = 0; this.setState({ sel: id, pop: false, scrolled: false }); }
  jump(key) {
    this.setState({ pop: false });
    const open = () => {
      const el = this.scroller && this.scroller.querySelector('[data-key="' + key + '"]');
      if (el) this.scroller.scrollTo({ top: el.offsetTop - (this.state.at === 'foot' ? 71 : 39), behavior: 'smooth' });
    };
    if (this.state.sel === 'w-feed') this.setState((s) => ({ files: s.files.map((f) => (f.key === key ? { ...f, open: true } : f)) }), open);
    else this.setState((s) => ({ fold: { ...s.fold, [key]: false } }), open);
  }
  toMessage() { if (this.scroller) this.scroller.scrollTo({ top: 0, behavior: 'smooth' }); setTimeout(() => this.field && this.field.focus({ preventScroll: true }), 260); }

  describe() {
    if (this.state.writing) { clearTimeout(this.t1); this.setState({ writing: false }); return; }
    this.setState({ writing: true });
    this.t1 = setTimeout(() => {
      const [subject, body] = this.state.made.length ? DATA.again : [DATA.subject, DATA.body];
      this.setState({ writing: false, subject, body });
    }, 1500);
  }
  commit() {
    const s = this.state;
    if (s.writing || !s.subject.trim() || !s.files.length) return;
    let files = s.files;
    if (!files.some((f) => f.lines.some((l) => changed(l) && l.st))) files = files.map((f) => ({ ...f, lines: f.lines.map((l) => (changed(l) ? { ...l, st: true } : l)) }));
    const took = files.filter((f) => f.lines.some((l) => changed(l) && l.st)).map((f) => ({ ...f, lines: onlyStaged(f.lines) }));
    const rest = files.map((f) => ({ ...f, letter: f.lines.some((l) => changed(l) && l.st) ? 'M' : f.letter, lines: leftAfterCommit(f.lines), gaps: {}, open: true })).filter((f) => f.lines.some(changed));
    const seq = s.seq + 1, id = 'n' + seq, hash = HASHES[s.seq % HASHES.length];
    const back = { files: s.files, made: s.made, tip: s.tip, ahead: s.ahead, seq: s.seq, subject: s.subject, body: s.body, sel: 'w-feed', lip: null };
    const row = { id, col: 0, color: 2, subject: s.subject.trim(), body: s.body.trim(), parents: [s.tip], author: 'Sam Rivera', date: 'Just now', ago: 'now', hash, files: took };
    this.setState({ files: rest, made: [row, ...s.made], tip: id, ahead: s.ahead + 1, seq, subject: '', body: '', sel: rest.length ? 'w-feed' : id, scrolled: false, pop: false });
    if (this.scroller) this.scroller.scrollTop = 0;
    this.say({ text: 'Committed', hash, undo: () => this.setState(back) });
  }
  push() {
    if (this.state.pushing || !this.state.ahead) return;
    this.setState({ pushing: true, lip: null });
    this.t2 = setTimeout(() => this.setState((s) => ({ pushing: false, ahead: 0, origin: s.tip })), 1300);
  }

__GRAPH__
  // A file as it's drawn. `live` files can be staged, and in B a file that's
  // partly staged is in both lists.
  fileView(f, live, list) {
    const s = this.state, mine = list === 'staged' ? isStaged : list === 'loose' ? isLoose : any;
    const edits = f.lines.filter(changed), all = edits.every(isStaged), some = edits.some(isStaged);
    const lines = list === 'staged' && !all ? onlyStaged(f.lines) : f.lines;
    const slot = list === 'staged' ? 'openS' : 'open';
    const open = live ? !!f[slot] : !s.fold[f.key], gaps = live ? f.gaps : s.gaps[f.key] || {};
    const seg = (l) => l.s.map((x) => ({ t: x[0], c: x[1] ? 'cw' : '' }));
    const tint = { ' ': '', '+': ' a', '-': ' d' };
    const uni = (l) => ({ cls: 'ul' + tint[l.k], o: l.o, n: l.n, segs: seg(l) });
    const half = (l, old) => l ? { cls: 'ha' + tint[l.k], num: old ? l.o : l.n, segs: seg(l) } : { cls: 'ha x', num: '', segs: [] };
    const pairs = (ls) => {
      const out = []; let gone = [], came = [];
      const flush = () => { for (let i = 0; i < Math.max(gone.length, came.length); i++) out.push({ l: half(gone[i], true), r: half(came[i], false) }); gone = []; came = []; };
      ls.forEach((l) => { if (l.k === '-') gone.push(l); else if (l.k === '+') came.push(l); else { flush(); out.push({ l: half(l, true), r: half(l, false) }); } });
      flush(); return out;
    };
    const draw = (ls) => s.split ? { uni: [], two: pairs(ls) } : { uni: ls.map(uni), two: [] };
    const parts = !open ? [] : partsOf(lines).map((p, i, every) => {
      const edits = p.lines.filter(changed), staged = live && list !== 'staged' && p.hunk && edits.every(isStaged) && !all;
      const id = p.from, shown = p.hunk ? !staged : !!gaps[id], news = p.lines.filter((l) => l.n);
      const toggle = () => live ? this.edit(f.key, (x) => ({ gaps: { ...x.gaps, [id]: true } })) : this.setState({ gaps: { ...s.gaps, [f.key]: { ...gaps, [id]: true } } });
      return {
        gap: !p.hunk && !shown, top: p.place === 'top', middle: p.place === 'middle', end: p.place === 'end', words: p.lines.length + ' unmodified lines', ctx: p.ctx, toggle,
        stagedLine: staged, span: news.length ? 'lines ' + news[0].n + '–' + news[news.length - 1].n : '', plus: '+' + count(p.lines, '+', any), minus: count(p.lines, '-', any) ? '−' + count(p.lines, '-', any) : '',
        shown, ...(shown ? draw(p.lines) : { uni: [], two: [] }),
        acts: live && p.hunk && shown, hbs: i && !gaps[every[i - 1].from] && !every[i - 1].hunk ? 'hbs' : 'hbs in', stageWord: list === 'staged' || all ? 'Unstage Hunk' : 'Stage Hunk', canDiscard: list !== 'staged' && !all,
        stage: () => (list === 'staged' || all) ? this.stage(f.key, false) : this.stageHunk(f.key, p, true), unstage: () => this.stageHunk(f.key, p, false), discard: () => this.discardHunk(f.key, p),
      };
    });
    const minus = count(f.lines, '-', mine);
    const on = list === 'staged' || (some && all), part = !on && some;
    return {
      key: f.key, name: f.name, dir: f.dir, letter: f.letter, lcls: 'fl l' + f.letter, plus: '+' + count(f.lines, '+', mine), minus: minus ? '−' + minus : '', open, shut: !open, parts,
      live, on, part, bx: on ? 'bx on' : part ? 'bx part' : 'bx', label: (on ? 'Unstage ' : 'Stage ') + f.name, check: () => this.stage(f.key, !on),
      turn: () => live ? this.edit(f.key, () => ({ [slot]: !open })) : this.setState({ fold: { ...s.fold, [f.key]: open } }),
      jump: () => this.jump(f.key),
    };
  }

  renderVals() {
    const s = this.state, top = s.at === 'top', live = s.sel === 'w-feed';
    const others = DATA.live.filter((r) => r.id !== 'w-feed');
    const feed = { ...DATA.live.find((r) => r.id === 'w-feed'), n: s.files.length, parents: [s.tip] };
    const rows = [feed, ...others, ...s.made, ...DATA.rows];
    const g = this.graph(rows), badges = {};
    DATA.badges.forEach(([id, b]) => { (badges[id] = badges[id] || []).push(b); });
    const add = (id, b) => { (badges[id] = badges[id] || []).unshift(b); };
    if (s.origin === s.tip) add(s.tip, { name: 'feed-retries', cls: 'bdg cur', remote: true });
    else { add(s.tip, { name: 'feed-retries', cls: 'bdg cur', remote: false }); add(s.origin, { name: 'feed-retries', cls: 'bdg ref', remote: true }); }
    const view = rows.map((r, i) => {
      const sel = r.id === s.sel, head = r.id === s.tip, x = g.cx(r.col) - 6, lane = `var(--l${r.color})`, ground = sel ? 'var(--sel)' : 'var(--bg)';
      const dot = (d, style) => `left:${x}px;width:${d}px;height:${d}px;${style}`;
      const base = { cls: sel ? 'hr sel' : 'hr', pick: () => this.pick(r.id), grid: `grid-template-columns:${g.cx(g.reach[i]) - 3}px minmax(0,1fr)` + (r.live ? '' : ' 30px'), ring: head };
      if (r.live) return { ...base, live: true, commit: false, ring: false, has: r.n > 0, words: r.n === 1 ? '1 uncommitted file' : r.n + ' uncommitted files', work: r.kind === 'work', wait: r.kind === 'wait', done: r.kind === 'done',
        say: r.say, ago: r.ago, sayCls: 'fade ' + ({ work: 'shim', wait: 'warn', done: 'mu' })[r.kind], dot: r.n ? dot(9.6, `background:${ground};border:1.6px solid ${lane}`) : dot(5.2, `background:${lane}`) };
      return { ...base, live: false, commit: true, badges: badges[r.id] || [], subject: r.subject, scls: head ? 'cut b' : 'cut', ago: r.ago, ringStyle: dot(14.8, `background:${ground};border:1.6px solid var(--cur)`), dot: dot(head ? 7.2 : 8, `background:${lane}`) };
    });

    const commit = rows.find((r) => r.id === s.sel) || feed, isCommit = !commit.live;
    const shown = live ? s.files : isCommit ? commit.files || (commit.id === 'f' ? DATA.tides : []) : [];
    const loose = s.files.filter((f) => f.lines.some((l) => changed(l) && !l.st)), staged = s.files.filter((f) => f.lines.some((l) => changed(l) && l.st));
    const sum = (fs, k, when) => fs.reduce((t, f) => t + count(f.lines, k, when), 0);
    const tot = (fs, when) => ({ plus: '+' + sum(fs, '+', when), minus: sum(fs, '-', when) ? '−' + sum(fs, '-', when) : '', n: fs.length });
    const n = staged.length, t = tot(shown, any), a = tot(loose, isLoose), b = tot(staged, isStaged);
    const state = !n ? 'bx' : loose.length ? 'bx part' : 'bx on';
    const ready = !!s.subject.trim() && !s.writing && s.files.length > 0;
    const pills = (defs) => defs.map(([label, on, act]) => ({ label, cls: on ? 'pill on' : 'pill', act }));
    const wrote = live && s.files.length > 0, small = top && wrote && s.scrolled;
    const folders = [...new Set(shown.map((f) => f.dir))], hit = (f) => !s.find || (f.dir + '/' + f.name).toLowerCase().includes(s.find.toLowerCase());
    const waiting = !live && s.files.length > 0, w = s.files.length === 1 ? '1 uncommitted file' : s.files.length + ' uncommitted files';
    const anyOpen = live ? s.files.some((f) => f.open) : shown.some((f) => !s.fold[f.key]);
    return {
      waits: s.files.length || '', theme: s.theme, themes: pills([['Light', !s.theme, () => this.setState({ theme: '' })], ['Dark', !!s.theme, () => this.setState({ theme: 'dk' })]]),
      places: pills([['On top (A)', top, () => this.setState({ at: 'top', scrolled: false })], ['At the foot (B)', !top, () => this.setState({ at: 'foot', scrolled: false })]]),
      again: () => { [this.t1, this.t2, this.t3].forEach(clearTimeout); if (this.scroller) this.scroller.scrollTop = 0; this.setState(begin()); },
      rows: view, gh: rows.length * ROW, ...Object.fromEntries(g.paths.map((p, i) => ['p' + i, p])), grCls: s.wide ? 'mid gr thin' : 'mid gr', grStyle: `flex:none;width:${s.wide ? 72 : 500}px`,
      paneCls: top ? 'pane bl' : 'pane bl foots', top, foot: !top, setScroller: this.setScroller, setField: this.setField, onScroll: (e) => { const on = e.target.scrollTop > 118; if (on !== this.state.scrolled) this.setState({ scrolled: on }); },
      cardTop: top && wrote, lipTop: top && !!s.lip, draftTop: top && waiting && !s.lip, waitText: w, draft: s.subject, reopen: () => this.pick('w-feed'),
      lipText: s.lip ? s.lip.text : '', lipHash: s.lip ? s.lip.hash : '', undo: () => this.state.lip && this.state.lip.undo(),
      isCommit, title: isCommit ? commit.subject : '', text: isCommit ? commit.body || '' : '', hasText: isCommit && !!commit.body, author: commit.author, date: commit.date, hash: commit.hash,
      hasFiles: shown.length > 0, noFiles: !shown.length, nothing: live ? 'No uncommitted changes' : isCommit ? "This commit's diff isn't drawn on this board. Try “Fix high water times for stations across the date line”." : "This worktree's files aren't drawn on this board.",
      tbCls: 'tb st' + (top ? '' : ' nob') + (live ? '' : ' nob') + (top && wrote ? ' up' : ''), boxOn: top && live, state, allOn: state === 'bx on', allPart: state === 'bx part', checkAll: () => this.stageAll(loose.length > 0),
      nText: shown.length === 1 ? '1 file' : shown.length + ' files', plus: t.plus, minus: t.minus, small, roomy: !small,
      splitCls: s.split ? 'ib n on' : 'ib n', turnSplit: () => this.setState({ split: !s.split }), wideCls: s.wide ? 'ib n on' : 'ib n', turnWide: () => this.setState({ wide: !s.wide }),
      foldAll: () => live ? this.setState({ files: s.files.map((f) => ({ ...f, open: !anyOpen })) }) : this.setState({ fold: Object.fromEntries(shown.map((f) => [f.key, anyOpen])) }), foldWord: anyOpen ? 'Fold every file' : 'Open every file',
      treeCls: s.pop ? 'tl on' : 'tl', turnTree: () => this.setState({ pop: !s.pop, find: '' }), pop: s.pop && shown.length > 0, find: s.find, onFind: (e) => this.setState({ find: e.target.value }), onFindKey: (e) => { if (e.key === 'Enter') { const f = shown.find(hit); if (f) this.jump(f.key); } if (e.key === 'Escape') this.setState({ pop: false }); },
      tree: folders.map((dir) => ({ dir, files: shown.filter((f) => f.dir === dir && hit(f)).map((f) => this.fileView({ ...f, open: false }, live)) })).filter((d) => d.files.length),
      files: (top || !live ? shown : loose).map((f) => this.fileView(f, live, !top && live ? 'loose' : '')), grouped: !top && live && loose.length > 0, nLoose: a.n, aPlus: a.plus, aMinus: a.minus,
      pile: !top && live && n > 0, staged: !top && live ? staged.map((f) => this.fileView(f, true, 'staged')) : [], nStaged: b.n, bPlus: b.plus, bMinus: b.minus, stageAll: () => this.stageAll(true), unstageAll: () => this.stageAll(false),
      footCard: !top && wrote ? 'card' : 'card only', foldStyle: `grid-template-rows:${wrote ? '1fr' : '0fr'};opacity:${wrote ? 1 : 0}`, footWait: !top && waiting && !s.lip, footLip: !top && !!s.lip, tab: wrote ? 0 : -1,
      writing: s.writing, notWriting: !s.writing, subject: s.subject, body: s.body, len: s.subject.length || '', hint: n ? 'Message for ' + n + ' staged file' + (n > 1 ? 's' : '') : 'Message for ' + s.files.length + ' file' + (s.files.length > 1 ? 's' : ''),
      onSubject: (e) => this.setState({ subject: e.target.value }), onBody: (e) => this.setState({ body: e.target.value }), onKey: (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); this.commit(); } },
      subjectOr: s.subject || 'Write a message', subjectCls: s.subject ? 'sjb fade' : 'sjb fade mu', toMessage: () => this.toMessage(), describe: () => this.describe(), genText: s.writing ? 'Stop' : 'Describe', genCls: s.writing ? 'tl on' : 'tl',
      goText: n ? 'Commit ' + n + (n === 1 ? ' File' : ' Files') : 'Stage All and Commit', goCls: ready ? 'go' : 'go off', commit: () => this.commit(),
      up: s.ahead > 0 && !s.pushing, ahead: s.ahead, pushing: s.pushing, push: () => this.push(), ahead_: s.ahead ? s.ahead + ' ahead of origin' : 'up to date with origin',
    };
  }
}
"""


def try_data() -> dict:
    def lines(f, staged: bool) -> list[dict]:
        out = []
        for l in f.lines:
            segs, at = [], 0
            for a, b in l.words:
                segs += [[l.text[at:a], 0], [l.text[a:b], 1]]
                at = b
            segs.append([l.text[at:] or ("" if segs else " "), 0])
            out.append({"k": l.kind, "o": l.old or "", "n": l.new or "", "st": staged and l.kind != " ", "s": [x for x in segs if x[0]]})
        return out
    pack = lambda f, staged=False: {"key": f.key, "letter": f.letter, "dir": f.folder, "name": f.name, "lines": lines(f, staged)}
    live, rows = [], []
    said = {"w-feed": ("work", "Run the feed tests", "3 min", 4), "w-off": ("wait", "Approval required: Download the home region's tiles", "2 min", 1),
            "w-rate": ("work", "Run the rate limit tests", "6 min", 2), "w-storm": ("done", "The morning digest is done and its tests pass", "11 min", 0)}
    badges: list = []
    for r in wk.history_rows(True):
        if r.live:
            kind, say, ago, n = said[r.id]
            live.append({"id": r.id, "live": True, "col": r.col, "color": r.color, "parents": r.parents, "kind": kind, "say": say, "ago": ago, "n": n})
            continue
        rows.append({"id": r.id, "col": r.col, "color": r.color, "subject": r.subject, "parents": r.parents, "author": r.author, "date": r.date, "ago": r.ago, "hash": r.hash})
        for cls, inner in re.findall(r'<span class="bdg ([^"]*)">(.*?)</span>(?=<span class="bdg|$)', r.badges):
            name = re.sub(r"<svg.*?</svg>", "", inner)
            name = re.sub(r"<.*", "", name)
            if name != "feed-retries":
                badges.append([r.id, {"name": name, "cls": f"bdg {cls}".strip(), "remote": "origin" in inner}])
    return {"feed": [pack(f, f.key in STAGED) for f in UNCOMMITTED], "tides": [pack(f) for f in COMMITTED], "live": live, "rows": rows, "badges": badges,
            "subject": SUBJECT, "body": BODY, "again": ["Test that a feed gives up after five failures", "Covers the last attempt, and a stale feed that's left alone."]}


def board_try() -> "Board":
    sif, sfor = wk.sc_if, wk.sc_for
    hole = lambda name: "{{" + name + "}}"
    btn = lambda cls, act, inner, label="": f'<button class="{cls}" type="button" onClick="{{{{{act}}}}}"' + (f' aria-label="{label}"' if label else "") + f">{inner}</button>"
    marks = lambda v: sif(f"{v}.work", mark("work")) + sif(f"{v}.wait", mark("wait")) + sif(f"{v}.done", mark("done"))
    pills = lambda name: sfor(name, "p", '<button class="{{p.cls}}" type="button" onClick="{{p.act}}">{{p.label}}</button>', 2)
    bar = (f'<div class="tbar"><span>Message</span>{pills("places")}<span style="margin-left:14px">Appearance</span>{pills("themes")}<span style="margin-left:14px"></span>{btn("pill", "again", "Start Over")}</div>')
    check = lambda v: sif(f"{v}.on", icon("check")) + sif(f"{v}.part", icon("minus"))

    sync = (sif("up", '<button class="sync act" type="button" onClick="{{push}}" aria-label="Push">↑{{ahead}}</button>') + sif("pushing", '<span class="mu" style="font-size:12.5px;padding:0 6px">Pushing…</span>'))
    chip = lambda mk, t: f'<button class="tab" type="button" style="gap:6px">{mk}{t}</button>'
    title = (f'<div class="trow"><button class="tab" type="button" style="font-weight:600">{icon("folder-git-2")}tideline{icon("chevron-down", "xs")}</button><span class="vs"></span>'
             + sif("top", f'<button class="tab" type="button" style="gap:6px">{icon("git-branch", "xs")}feed-retries{icon("chevron-down", "xs")}</button>{sync}{ib("fetch", "Fetch from origin")}<span class="vs"></span>')
             + chip(mark("wait"), '<span class="warn">1 needs approval</span>') + chip(mark("work"), "2 working") + chip(mark("done"), "1 finished")
             + '<span class="sp"></span>' + ib("arrow-up-down", "Order of history") + ib("user", "Who commits go out as") + ib("search", "Go to a branch, tag or stash") + "</div>")

    row = ('<button class="{{r.cls}}" type="button" style="{{r.grid}}" onClick="{{r.pick}}"><span></span>' + sif("r.ring", '<span class="gd" style="{{r.ringStyle}}"></span>') + '<span class="gd" style="{{r.dot}}"></span>'
           + sif("r.live", '<span class="s">' + sif("r.has", '<span class="mu" style="flex:none">{{r.words}}</span><span class="vs" style="margin:0 3px"></span>') + marks("r")
                 + '<span class="{{r.sayCls}}" style="flex:1 1 0">{{r.say}}</span><span class="mu num" style="font-size:12px;width:40px;text-align:right;flex:none">{{r.ago}}</span></span>')
           + sif("r.commit", '<span class="s">' + sfor("r.badges", "b", '<span class="{{b.cls}}">{{b.name}}' + sif("b.remote", '<span class="bs"></span><span class="ro">origin</span>') + "</span>", 1)
                 + '<span class="{{r.scls}}">{{r.subject}}</span></span><span class="dt n">{{r.ago}}</span>') + "</button>")
    svg = '<svg class="gsvg" width="70" height="{{gh}}" aria-hidden="true">' + "".join(f'<path class="ln" d="{{{{p{i}}}}}" style="stroke:var(--l{i})"></path>' for i in (7, 6, 5, 4, 3, 1, 2, 0)) + "</svg>"
    left = f'<div class="{{{{grCls}}}}" style="{{{{grStyle}}}}"><div class="hist grow" style="overflow-y:auto">{svg}{sfor("rows", "r", row, 20)}</div></div>'

    # a file, its gaps and its hunks
    segs = lambda v: sfor(f"{v}.segs", "g", '<span class="{{g.c}}">{{g.t}}</span>', 1)
    uni = '<div class="{{l.cls}}"><i></i><span>{{l.o}}</span><span>{{l.n}}</span><code>' + segs("l") + "</code></div>"
    two = "<div class=\"sl\">" + "".join(f'<div class="{{{{d.{x}.cls}}}}"><i></i><span>{{{{d.{x}.num}}}}</span><code>{segs("d." + x)}</code></div>' for x in "lr") + "</div>"
    part = (sif("p.gap", '<button class="gap" type="button" onClick="{{p.toggle}}">' + sif("p.top", icon("chevron-up")) + sif("p.middle", icon("chevrons-up-down")) + sif("p.end", icon("chevron-down"))
                + '<span>{{p.words}}</span><span class="ctx cut">{{p.ctx}}</span></button>')
            + sif("p.stagedLine", f'<div class="shk"><button class="bx on" type="button" aria-label="Unstage Hunk" onClick="{{{{p.unstage}}}}">{icon("check")}</button><span>Staged</span><span class="num">{{{{p.span}}}}</span>'
                  '<span class="cn"><span class="plus">{{p.plus}}</span><span class="minus">{{p.minus}}</span></span></div>')
            + sif("p.shown", '<div class="hun">' + sfor("p.uni", "l", uni, 4) + sfor("p.two", "d", two, 0)
                  + sif("p.acts", '<div class="{{p.hbs}}">' + sif("p.canDiscard", '<button class="pw red" type="button" onClick="{{p.discard}}">Discard Hunk</button>')
                        + '<button class="pw" type="button" onClick="{{p.stage}}">{{p.stageWord}}</button></div>') + "</div>"))
    file_ = ('<div class="fb" data-key="{{f.key}}"><div class="fhd">' + sif("f.live", '<button class="{{f.bx}}" type="button" aria-label="{{f.label}}" onClick="{{f.check}}">' + check("f") + "</button>")
             + '<button class="fnm" type="button" onClick="{{f.turn}}">' + sif("f.open", icon("chevron-down", "xs")) + sif("f.shut", icon("chevron-right", "xs"))
             + '<span class="{{f.lcls}}">{{f.letter}}</span><span class="fn cut">{{f.name}}</span><span class="ff cut">{{f.dir}}</span></button>'
             '<span class="cn"><span class="plus">{{f.plus}}</span><span class="minus">{{f.minus}}</span></span><span style="width:4px"></span></div>'
             + sif("f.open", '<div class="code">' + sfor("f.parts", "p", part, 3) + "</div>") + "</div>")

    # the message
    fields = ('<div class="txt">' + sif("writing", '<div class="bars"><i style="width:62%"></i><i style="width:92%;margin-top:6px"></i></div>')
              + sif("notWriting", '<div style="display:flex;gap:10px"><input class="f1" aria-label="Commit message, first line" ref="{{setField}}" tabIndex="{{tab}}" placeholder="{{hint}}" value="{{subject}}" onChange="{{onSubject}}" onKeyDown="{{onKey}}"><span class="num mu" style="font-size:11px">{{len}}</span></div>'
                    '<textarea class="f2" aria-label="Commit message, the rest" tabIndex="{{tab}}" value="{{body}}" onChange="{{onBody}}" onKeyDown="{{onKey}}"></textarea>') + "</div>")
    go_ = f'<span class="{{{{goCls}}}}"><button type="button" tabIndex="{{{{tab}}}}" onClick="{{{{commit}}}}">{{{{goText}}}}</button></span>'
    tools = (f'<div class="tools">{MODE}<button class="{{{{genCls}}}}" type="button" tabIndex="{{{{tab}}}}" onClick="{{{{describe}}}}">{icon("claude", "s")}{{{{genText}}}}</button>{SHIELD}<span class="sp"></span>{go_}</div>')
    lipped = (f'{icon("check", "s")}<span>{{{{lipText}}}} <span class="mono" style="font-size:12px">{{{{lipHash}}}}</span></span><span class="sp"></span>'
              '<button class="pw act" type="button" style="height:24px;font-weight:500" onClick="{{undo}}">Undo</button>')
    waiting = f'{lane_ring()}<span class="m">{{{{waitText}}}}</span><span class="mu fade" style="flex:1 1 0">{{{{draft}}}}</span>'

    tree = ('<div class="pop tree" style="left:30px;top:38px;width:340px;padding-bottom:7px"><div class="fld" style="height:40px">' + icon("search")
            + '<input class="f1" style="font-weight:400" aria-label="Filter files" placeholder="Filter files" value="{{find}}" onChange="{{onFind}}" onKeyDown="{{onFindKey}}"></div><div style="height:5px"></div>'
            + sfor("tree", "d", f'<div class="fo">{icon("folder", "s")}<span>{{{{d.dir}}}}</span></div>' + sfor("d.files", "f", '<div class="fr" style="padding-left:18px">'
                   + sif("f.live", '<button class="{{f.bx}}" type="button" aria-label="{{f.label}}" onClick="{{f.check}}">' + check("f") + "</button>")
                   + '<button class="fnm" type="button" onClick="{{f.jump}}"><span class="{{f.lcls}}">{{f.letter}}</span><span class="fn cut" style="font-weight:400">{{f.name}}</span><span class="lc"><span class="plus">{{f.plus}}</span><span class="minus">{{f.minus}}</span></span></button></div>', 2), 2)
            + "</div>")
    tb = ('<div class="{{tbCls}}">' + sif("boxOn", '<button class="{{state}}" type="button" aria-label="Stage or unstage every file" onClick="{{checkAll}}">' + sif("allOn", icon("check")) + sif("allPart", icon("minus")) + "</button>")
          + f'<button class="{{{{treeCls}}}}" type="button" onClick="{{{{turnTree}}}}">{{{{nText}}}}<span class="plus num">{{{{plus}}}}</span><span class="minus num">{{{{minus}}}}</span>{icon("chevron-down", "xxs")}</button>'
          + sif("small", f'<span class="vs"></span><button class="{{{{subjectCls}}}}" type="button" onClick="{{{{toMessage}}}}">{{{{subjectOr}}}}</button>{go_}<span style="width:3px"></span>')
          + sif("roomy", '<span class="sp"></span>') + btn("{{splitCls}}", "turnSplit", icon("columns-2"), "Side by side") + sif("roomy", btn("ib n", "foldAll", icon("chevrons-down-up"), "{{foldWord}}"))
          + btn("{{wideCls}}", "turnWide", icon("maximize-2"), "Expand") + sif("pop", tree) + "</div>")
    head = ('<div class="chead"><div class="ti">{{title}}</div>' + sif("hasText", '<div style="margin:2px 0 4px">{{text}}</div>')
            + '<div class="me"><span>{{author}}</span><span>·</span><span>{{date}}</span><span>·</span><span class="mono" style="font-size:11.5px">{{hash}}</span></div></div>')
    gh = lambda title_, n, p, m, act, words_, st: (f'<div class="gh line{st}"><span class="gt">{title_}</span><span class="mu">{hole(n)}</span><span class="plus num">{hole(p)}</span><span class="minus num">{hole(m)}</span><span class="sp"></span>'
                                                   f'<button class="pw" type="button" style="height:22px;padding:0 6px" onClick="{hole(act)}">{words_}</button></div>')
    pane = ('<div class="{{paneCls}}">'
            + sif("lipTop", f'<div class="draft">{lipped}</div>') + sif("draftTop", f'<button class="draft" type="button" onClick="{{{{reopen}}}}">{waiting}{icon("chevron-down", "s")}</button>')
            + '<div class="scr" ref="{{setScroller}}" onScroll="{{onScroll}}">' + sif("cardTop", f'<div class="mcard">{fields}{tools}</div>') + sif("isCommit", head)
            + sif("hasFiles", tb) + sif("grouped", gh("Unstaged", "nLoose", "aPlus", "aMinus", "stageAll", "Stage All", " st"))
            + sfor("files", "f", file_, 4) + sif("noFiles", '<div class="blank" style="height:300px"><span style="max-width:340px">{{nothing}}</span></div>') + '<div style="height:60px"></div></div>'
            + sif("pile", '<div class="pile">' + gh("Staged", "nStaged", "bPlus", "bMinus", "unstageAll", "Unstage All", "") + sfor("staged", "f", file_, 2) + "</div>")
            + sif("foot", '<div class="foot">' + sif("footLip", f'<div class="lip">{lipped}</div>') + sif("footWait", f'<button class="lip" type="button" onClick="{{{{reopen}}}}">{waiting}{icon("chevron-up", "s")}<span style="width:4px"></span></button>')
                  + f'<div class="{{{{footCard}}}}"><div class="fold" style="{{{{foldStyle}}}}"><div>{fields}{tools}</div></div>'
                  + f'<div class="strip"><button class="br" type="button">{icon("git-branch", "xs")}feed-retries{icon("chevron-down", "xxs")}</button><span class="mu cut" style="font-size:12.5px">{{{{ahead_}}}}</span><span class="vs"></span>'
                    f'<span class="ag">{icon("claude", "s")}<span class="fade shim">Run the feed tests</span></span><span class="sp"></span>{sync}{ib("fetch", "Fetch from origin", "n")}</div></div></div>')
            + "</div>")
    side = SIDEBAR.replace(f'<span class="cnt">{len(td.FEED)}</span>', '<span class="cnt">{{waits}}</span>', 1)
    body = (f'<div class="w {{{{theme}}}} try" style="width:{wk.TRY_W}px;height:{wk.TRY_H}px">{bar}<div class="win" style="width:{W}px;height:{H}px">{side}<div class="main">{title}'
            f'<div style="flex:1;min-height:0;display:flex">{left}{pane}</div></div></div></div>')
    made = re.search(r"  graph\(rows, live\) \{.*?\n  \}\n", wk.TRY_JS, re.S).group(0)
    script = TRY_JS.replace("__GRAPH__", made).replace("__DATA__", json.dumps(try_data(), ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")).strip()
    return Board("Ch-Try.dc.html", "Try it · A, and B beside it", wk.TRY_W, wk.TRY_H, wk.page("Try it", body, wk.TRY_W, wk.TRY_H, script, CSS + wk.TRY_CSS + TRY_CSS, dark=None), interactive=True,
                 note="Press Play. Check a file and it folds. Scroll, and the message shrinks into the row with the count. Point at a hunk in ingest.test.ts and stage only that one. Click “unmodified lines” to see them, and “4 files” for the tree. Pick “Fix high water times…” in the graph to see the message fold, then click the bar to go back. The pills move the message to the foot, so you can feel A and B with the same files. Only that commit, your own commits and these four files have diffs.")


# ---------------------------------------------------------------- the page


def all_boards() -> list[list["Board"]]:
    return [
        [board_today(), board_a(True), board_b(True), board_c(True)],
        [board_a(False), board_b(False), board_c(False)],
        [board_try()],
        [board_scrolled(), board_tree(), board_wide()],
        [board_rows()],
    ]


TITLES = [
    "The message beside the files it's about",
    "The same three, with a commit selected",
    "Try it",
    "A, up close",
    "Every state of a file's row",
]

INTROS = [
    "The file list and the diff become one scroll, the way Claude and Codex show changes. Each file is a row that opens to its diff, and its check stages it. The message leaves the graph and joins that pane. A, B and C differ in where the message goes, what happens to a file when you check it, and where the branch's row ends up. They're all the same four files at 1440 by 900.",
    "This is the part you like about the bar today: pick something else and the message folds to one line that says what's waiting. Each board sits under the one it folds from.",
    "A and B, working, with the same files.",
    "What A needs besides the first board: the small bar, the file tree and the expanded view.",
    "These hold for A, B and C, apart from which side the check is on.",
]

EXTRA_NOTES = {
    "nChPick": {
        "x": 1080, "row": 0, "w": 900,
        "text": "I'd build A. The message sits beside the row you selected in the graph, and in the same place a commit's own message goes, so the pane always reads the same way. Files stay put when you check them. B is the safest step from today and keeps Git's two lists, but it's the tallest. From C I'd take side by side as a toggle and leave the narrow graph.",
    },
    "nChOpen": {
        "x": 2060, "row": 0, "w": 900,
        "text": "Still open. In Claude and Codex the check means “viewed”, and here it changes Git's index, so I drew it as a checkbox on the left rather than their round mark. Decision 30 turned checkboxes down because they'd be Roga's own state. These aren't, since the index is what they show, but a partly staged file now needs one diff with both halves in it. Decision 9's text view shows one file at a time, and main-window.md says one scroll needs a prototype first, so speed in a commit with thousands of files is the thing to test. A window too narrow for the pane beside the graph isn't drawn, and neither is the title row there.",
    },
}

# The boards with a commit selected sit under the ones they fold from.
STARTS = [0, W + 80, 0, 0, 0]


@click.command()
@click.option("--out", "out", type=click.Path(file_okay=False, path_type=Path), required=True, help="The folder that holds project/.")
@click.option("--canvas", "canvas", type=click.Path(dir_okay=False, exists=True, path_type=Path), help="A canvas.json to add the Changes page to.")
def main(out: Path, canvas: Path | None) -> None:
    """Write the Changes boards, and optionally merge them into a canvas.json."""
    rows = all_boards()
    project = out / "project"
    project.mkdir(parents=True, exist_ok=True)
    for b in (b for r in rows for b in r):
        (project / b.file).write_text(b.html)
        click.echo(f"{b.file}  {b.w}×{b.h}  {len(b.html) // 1024} KB")
    if not canvas:
        return
    boards: dict[str, dict] = {}
    notes: dict[str, dict] = {}
    tops: list[int] = []
    y = 0
    for index, row in enumerate(rows):
        tops.append(y)
        left = STARTS[index]
        width = sum(b.w for b in row) + 80 * (len(row) - 1)
        notes[f"tCh{index}"] = {"x": left, "y": y - 520, "text": TITLES[index], "kind": "title1", "maxW": max(width, 2000), "page": PAGE_ID}
        notes[f"nCh{index}"] = {"x": left, "y": y - 340, "w": 1000, "text": INTROS[index], "page": PAGE_ID}
        x = left
        for b in row:
            boards[b.file] = {"x": x, "y": y, "w": b.w, "h": b.h, "page": PAGE_ID, "title": b.title, **({"is_interactive": True} if b.interactive else {})}
            notes["n" + re.sub(r"[^A-Za-z0-9]", "", b.file.removesuffix(".dc.html"))] = {"x": x, "y": y + b.h + 40, "w": min(b.w, 720), "text": b.note, "page": PAGE_ID}
            x += b.w + 80
        y += max(b.h for b in row) + 40 + 300 + 640
    for key, note in EXTRA_NOTES.items():
        notes[key] = {"x": note["x"], "y": tops[note["row"]] - 340, "w": note["w"], "text": note["text"], "page": PAGE_ID}

    data = json.loads(canvas.read_text())
    clashes = sorted(k for k in notes if k in data["notes"] and data["notes"][k].get("page") != PAGE_ID)
    clashes += sorted(k for k in boards if k in data["boards"] and data["boards"][k].get("page") != PAGE_ID)
    if clashes:
        raise click.ClickException(f"Already used on other pages: {', '.join(clashes)}")
    stale = sorted(k for k, v in data["boards"].items() if v.get("page") == PAGE_ID and k not in boards)
    for kind, mine in (("boards", boards), ("notes", notes)):
        data[kind] = {k: v for k, v in data[kind].items() if v.get("page") != PAGE_ID} | mine
    data["order"] = [f for f in data["order"] if f in data["boards"]] + [f for f in boards if f not in data["order"]]
    if not any(p["id"] == PAGE_ID for p in data["pages"]):
        data["pages"].append({"id": PAGE_ID, "name": PAGE_NAME})
    canvas.write_text(json.dumps(data, ensure_ascii=False, indent=2))
    click.echo(f"Merged {len(boards)} boards and {len(notes)} notes into {canvas}")
    for name in stale:
        click.echo(f"No longer drawn, remove from the canvas: project/{name}")


if __name__ == "__main__":
    main()
