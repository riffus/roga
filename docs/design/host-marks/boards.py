# /// script
# requires-python = ">=3.11"
# dependencies = ["click>=8.1"]
# ///
"""Draws the "Host marks and branch colors" boards for the Roga design canvas.

A remote shows its host's mark instead of a cloud, which frees color to say
which line of the graph a branch is. The default branch keeps one color, and a
branch that was never pushed has a faint version of its own.

    uv run docs/design/host-marks/boards.py --out /path/to/root --canvas /path/to/root/project/canvas.json

It borrows the Branches page's base styles and icons from
../branch-list/boards.py.
"""

from __future__ import annotations

import importlib.util
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

import click

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("branch_list_boards", HERE.parent / "branch-list" / "boards.py")
bl = importlib.util.module_from_spec(_spec)
sys.modules[_spec.name] = bl
_spec.loader.exec_module(bl)

esc = bl.esc
Board = bl.Board

# The canvas has as many pages as it can hold, so these go under the last row of
# the page where the clouds' colors were drawn.
PAGE_ID = "localremote"
PREFIX = "Hm"

I = {k: bl.svg(v) for k, v in bl.P.items()}
for _name in ("tag", "globe", "server", "circle-dashed", "git-fork"):
    I[_name] = bl.svg(bl.lucide(_name))


# ---------------------------------------------------------------- colors

# Each lane's color, then its text and its fill, light and dark, from
# ThemeColors.monokai. Where a lane had no color for text, it's the same hue
# taken deeper in light mode until it clears 4.5:1 on white.
LANES = {
    "pink": ("#db1c61", "#cd1755", "#cd1755", "#ff3478", "#ff6a9a"),
    "sky": ("#10819e", "#00566e", "#10819e", "#66d9ef", "#66d9ef"),
    "green": ("#608a00", "#4d7000", "#4d7000", "#a6e22e", "#a6e22e"),
    "violet": ("#7240c0", "#6234ab", "#6234ab", "#ae81ff", "#c4a2ff"),
    "yellow": ("#968505", "#6b5f00", "#6b5f00", "#e6db74", "#eee59a"),
    "blue": ("#2552aa", "#2552aa", "#2552aa", "#6796e6", "#8fb0ee"),
    "stone": ("#676450", "#5c5946", "#5c5946", "#a59f85", "#bdb79d"),
    "seafoam": ("#0d906d", "#0a6e53", "#0a6e53", "#a1efe4", "#b9f3eb"),
    "ink": ("#3a3a38", "#1f1f1e", "#3a3a38", "#dcdcd8", "#ececea"),
    "gray": ("#76766f", "#1f1f1e", "#5c5c58", "#a9a9a3", "#ececea"),
}
# A dark fill is the line's color, except pink, which is lifted until the dark
# text on it clears 4.5:1.
DARK_FILL = {"pink": "#ff4d89"}
SURFACE = {"l": "#ffffff", "d": "#222222"}
# How much of a branch's color is left in a faint edge, name, fill and icon, in
# percent. Light mode has less room to fade a name before it's under 4.5:1.
FAINT = {"l": {"e": 45, "n": 90, "f": 12, "i": 88}, "d": {"e": 45, "n": 86, "f": 22, "i": 75}}


def _rgb(h: str) -> list[float]:
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def mix(a: str, b: str, share: int) -> str:
    return "#" + "".join(f"{round(p * share / 100 + q * (100 - share) / 100):02x}" for p, q in zip(_rgb(a), _rgb(b)))


def _theme_vars(theme: str) -> str:
    out = []
    for name, (lm, lt, lf, dm, dt) in LANES.items():
        c, t, f = (lm, lt, lf) if theme == "l" else (dm, dt, DARK_FILL.get(name, dm))
        k, bg = FAINT[theme], SURFACE[theme]
        out.append(f".th-{theme} .c-{name}{{--c:{c};--t:{t};--f:{f};--ce:{mix(c, bg, k['e'])};--cn:{mix(t, bg, k['n'])};"
                   f"--cf:{mix(c, bg, k['f'])};--ci:{mix(c, bg, k['i'])}}}")
    return "\n".join(out)


CSS = bl.CSS + "\n" + _theme_vars("l") + "\n" + _theme_vars("d") + r"""
.th-l{--onf:#fff;--bedge:#bdbdb8;--oth:#55554f;--mk:#1f1f1e;--mk2:#8a8a84;--cloud:#10819e}
.th-d{--onf:#272822;--bedge:#62625c;--oth:#c4c4be;--mk:#ececea;--mk2:#85857f;--cloud:#66d9ef}
.th-d>.cell>.cap{color:#1f1f1e}
.th-d>.cell>.cap i{color:#5c5c58}
.ui{font:13px/1.3 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;background:var(--surface);color:var(--tx)}

/* Remotes' marks. */
.m{display:inline-grid;place-items:center;width:13px;height:13px;flex:none;color:var(--mk)}
.m svg{width:13px;height:13px;stroke-width:2.2}
.m.fl svg{fill:currentColor;stroke:none}
.m.no{color:var(--mk2)}
.m.lc{color:var(--c)}
.m.lc.no{color:color-mix(in srgb,var(--c) 50%,var(--surface))}
.m.gone{color:var(--mk2)}
.m.cl.f svg{fill:currentColor}
.m.sky{color:var(--cloud)}
.m b{font-weight:600}
.ms{display:inline-flex;align-items:center;gap:3px}
.lt{font-size:10px;font-weight:600;line-height:1;margin-left:-1px;color:var(--tx2)}
.wd{font-weight:400;color:var(--tx2)}
.ini{display:inline-grid;place-items:center;width:13px;height:13px;border-radius:50%;background:var(--mk);color:var(--surface);font-size:8.5px;font-weight:700;line-height:1}
.ini.no{background:var(--mk2)}

/* Badges. */
.b{display:inline-flex;align-items:center;gap:4px;height:18px;padding:0 6px;border-radius:5px;background:var(--surface);font-size:11px;font-weight:500;line-height:1;flex:none;white-space:nowrap}
.b>svg{width:11px;height:11px;stroke-width:2.3}
.b.br{box-shadow:inset 0 0 0 1px var(--c);color:var(--t)}
.b.here{background:var(--f);color:var(--onf);font-weight:700}
.b.here .m,.b.here .m.no,.b.here .m.lc,.b.here .m.sky,.b.here .lt,.b.here .wd{color:var(--onf)}
.b.here .ini{background:var(--onf);color:var(--f)}
.b.rm,.b.tg{box-shadow:inset 0 0 0 1px var(--bedge);color:var(--oth)}
.b.red{box-shadow:inset 0 0 0 1px var(--red);color:var(--red)}
.b.lo{box-shadow:inset 0 0 0 1px var(--ce);color:var(--cn)}
.b.here.lo{background:var(--cf);color:var(--t)}
.b.dash{box-shadow:none;border:1px dashed var(--c);padding:0 5px;color:var(--t)}
.b.here.dash{background:var(--cf)}
.b.pale{box-shadow:none;background:color-mix(in srgb,var(--c) 14%,var(--surface));color:var(--t)}
.b.here.pale{background:color-mix(in srgb,var(--c) 34%,var(--surface))}

/* History. */
.hist2{position:relative;padding:4px 0 8px}
.hist2 svg.g{position:absolute;left:0;top:4px;overflow:visible}
.h2{position:relative;height:28px;display:flex;align-items:center;gap:6px;padding-right:12px;white-space:nowrap;min-width:0}
.h2 .msg{flex:1 1 auto;min-width:0;overflow:hidden;text-overflow:ellipsis}
.h2.cur .msg{font-weight:600}
.h2 .msg.w{color:var(--tx2)}
.h2 .hs{color:var(--tx3);font:11.5px ui-monospace,"SF Mono",Menlo,monospace;flex:none}

/* The window. */
.w2{width:880px;flex:none;border-radius:10px;overflow:hidden;box-shadow:0 0 0 .5px rgba(0,0,0,.14),0 2px 8px rgba(0,0,0,.06)}
.wt{height:44px;display:flex;align-items:center;gap:8px;padding:0 10px 0 12px;background:var(--title);border-bottom:1px solid var(--line);white-space:nowrap}
.wt .ic{color:var(--tx2);display:grid}
.wt .ic svg{width:15px;height:15px;stroke-width:1.8}
.wt .ic.k{color:var(--c)}
.wt .ic.k.lo{color:var(--ci)}
.wt .up{display:inline-flex;align-items:center;gap:4px;color:var(--tx2)}
.wt .cv{margin-left:0}
.wt b{font-weight:600}
.wb{display:flex;align-items:stretch}
.wb .hist2{width:608px;flex:none;border-right:1px solid var(--line)}
.wb .pn{flex:1;min-width:0}
.pr{height:28px;display:flex;align-items:center;gap:6px;margin:0 6px;padding:0 8px;border-radius:6px;white-space:nowrap}
.pr .ri{width:14px;color:var(--tx2)}
.pr .ri svg{width:12px;height:12px;stroke-width:2.4}
.pr .ri.k{color:var(--c)}
.pr .ri.k.lo{color:var(--ci)}
.pr .ri.gh{color:var(--tx3)}
.pr .ri.gh svg{stroke-dasharray:3.2 3.4}
.pr .n2{min-width:0;overflow:hidden;text-overflow:ellipsis}
.pr .n2.dim{color:var(--tx2)}
.pr .n2.pill{height:20px;line-height:20px;padding:0 7px;margin-left:-3px;border-radius:5px;font-weight:600;background:var(--f);color:var(--onf)}
.pr .n2.pill.lo{background:var(--cf);color:var(--t)}
.pr .tr{margin-left:auto;display:flex;align-items:center;gap:6px;color:var(--tx2);font-size:12px}
.pr .ad{color:var(--tx2);font-size:11.5px;overflow:hidden;text-overflow:ellipsis;min-width:0}

/* Grids of cases. */
.gr{display:grid;column-gap:24px;row-gap:10px;align-items:center}
.gh2{font-size:13px;font-weight:600;color:var(--wtx);line-height:17px;align-self:end;padding-bottom:2px}
.gh2 i,.gl i{display:block;font-style:normal;font-weight:400;color:var(--wtx2);font-size:12px;line-height:16px;margin-top:2px}
.gl{font-size:13px;font-weight:500;color:var(--wtx);line-height:17px}
.ce{border-radius:8px;box-shadow:0 0 0 .5px rgba(0,0,0,.12);display:flex;flex-direction:column;justify-content:center;min-width:0;overflow:hidden}
.ce.pad{padding:0 14px;flex-direction:row;align-items:center;justify-content:flex-start;gap:14px;height:44px}
.ce.row{flex-direction:row;align-items:center;justify-content:flex-start;gap:10px;height:40px;padding:0 12px}
.ce .lbl{color:var(--tx2);font-size:11.5px}
.big .m,.big .m svg{width:34px;height:34px}
.big .m svg{stroke-width:1.9}
.btn{display:inline-flex;align-items:center;height:24px;padding:0 12px;border-radius:6px;background:var(--red);color:var(--onf);font-size:12.5px;font-weight:600}
.pl{display:flex;flex-direction:column;padding:4px 0}
"""


# ---------------------------------------------------------------- marks

def _mark_file(name: str) -> str:
    # The ones the app has are with its icons.
    files = (HERE.parent / "icons" / "hosts" / f"{name}.svg", HERE / "marks" / f"{name}.svg")
    text = next(f for f in files if f.exists()).read_text()
    return bl.svg(re.search(r"(<path .*?)/>", text).group(1) + "></path>")


FILLED = {n: _mark_file(n) for n in ("github", "gitlab", "bitbucket", "azure-devops")}
# Lucide's old GitHub icon, which it has since dropped along with other brands.
GITHUB_LINE = bl.svg('<path d="M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 '
                     '1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 '
                     '1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4"></path><path d="M9 18c-4.51 2-5-2-7-2"></path>')


def mark(host: str, state: str, style: str) -> str:
    """A remote's mark. state is f when a branch here tracks it, o when nothing
    does and g when the upstream is gone. style is cloud (today), tint (in the
    branch's color) or ink."""
    if style == "cloud":
        return f'<span class="m cl sky {state}">{I["cloud"]}</span>'
    if state == "g":
        return f'<span class="m gone">{I["circle-dashed"]}</span>'
    cls = " lc" if style == "tint" else ""
    cls += " no" if state == "o" else ""
    if host in FILLED:
        return f'<span class="m fl{cls}">{FILLED[host]}</span>'
    return f'<span class="m{cls}">{I[host]}</span>'


def badge(kind: str, name: str, c: str, marks: str = "", *, lo: str = "") -> str:
    """kind is here, br, rm (a remote's copy), tg or red. lo is the way a branch
    that isn't on a remote is drawn."""
    icon = I["tag"] if kind == "tg" else ""
    ms = f'<span class="ms">{marks}</span>' if marks else ""
    return f'<span class="b {kind}{" " + lo if lo else ""} c-{c}">{icon}<span>{esc(name)}</span>{ms}</span>'


# ---------------------------------------------------------------- history

X0, DX, RH = 16, 12, 28


@dataclass
class H:
    id: str
    col: int
    lane: str                       # whose line it's on, which a scheme colors
    subject: str = ""
    parents: tuple[str, ...] = ()
    refs: tuple = ()                # (kind, name, remotes' states)
    local: bool = False             # no remote has it, so its line down is dashed
    wt: bool = False                # a worktree's uncommitted changes
    here: bool = False


def graph(rows: list[H], colors: dict[str, str], theme: str) -> tuple[str, list[int]]:
    """The graph's lines and dots, and the furthest column each row reaches."""
    at = {r.id: i for i, r in enumerate(rows)}
    reach = [r.col for r in rows]
    pick = 0 if theme == "l" else 3
    bg = SURFACE[theme]
    hexes = {lane: LANES[c][pick] for lane, c in colors.items()}
    lines, dots = [], []
    x = lambda col: X0 + col * DX
    y = lambda i: i * RH + RH // 2
    for i, r in enumerate(rows):
        for n, pid in enumerate(r.parents):
            j = at.get(pid)
            end_y, pcol = (y(j), rows[j].col) if j is not None else (len(rows) * RH, r.col)
            lane = r.lane if n == 0 else rows[j].lane
            dash = ' stroke-dasharray="3 3"' if r.local or r.wt else ""
            x1, y1, x2 = x(r.col), y(i), x(pcol)
            if n == 0:
                if x1 == x2:
                    d = f"M{x1} {y1}V{end_y}"
                else:
                    bend = min(11, abs(x1 - x2))
                    side = 1 if x1 > x2 else -1
                    d = f"M{x1} {y1}V{end_y - 13}Q{x1} {end_y} {x1 - side * bend} {end_y}H{x2}"
                through = r.col
            else:
                d = f"M{x1} {y1}H{x2 - 11}Q{x2} {y1} {x2} {y1 + 13}V{end_y}"
                through = pcol
            lines.append(f'<path d="{d}" stroke="{hexes[lane]}" stroke-width="1.5" fill="none"{dash}></path>')
            last = j if j is not None else len(rows) - 1
            for k in range(i, last + 1):
                reach[k] = max(reach[k], through)
        color = hexes[r.lane]
        cx, cy = x(r.col), y(i)
        if r.wt:
            dots.append(f'<circle cx="{cx}" cy="{cy}" r="3.2" fill="{bg}" stroke="{color}" stroke-width="1.5"></circle>')
        elif r.here:
            ring = LANES[colors.get("ring", colors[r.lane])][pick]
            dots.append(f'<circle cx="{cx}" cy="{cy}" r="6" fill="{bg}" stroke="{ring}" stroke-width="1.5"></circle>'
                        f'<circle cx="{cx}" cy="{cy}" r="3.6" fill="{color}" stroke="none"></circle>')
        else:
            dots.append(f'<circle cx="{cx}" cy="{cy}" r="4" fill="{color}" stroke="none"></circle>')
    w = X0 + (max(reach) + 1) * DX
    h = len(rows) * RH
    return (f'<svg class="g" width="{w}" height="{h}" viewBox="0 0 {w} {h}" aria-hidden="true">{"".join(lines + dots)}</svg>', reach)


def history(rows: list[H], colors: dict[str, str], theme: str, draw, *, hashes: bool = True, width: int | None = None) -> str:
    svg, reach = graph(rows, colors, theme)
    out = []
    for r, far in zip(rows, reach):
        bs = "".join(draw(r, ref) for ref in r.refs)
        hs = f'<span class="hs">{r.id}</span>' if hashes and not r.wt else ""
        out.append(f'<div class="h2{" cur" if r.here else ""}" style="padding-left:{X0 + far * DX + 13}px">{bs}'
                   f'<span class="msg{" w" if r.wt else ""}">{esc(r.subject)}</span>{hs}</div>')
    style = f' style="width:{width}px"' if width else ""
    return f'<div class="hist2"{style}>{svg}{"".join(out)}</div>'


# The history in the site's screenshots, with one remote on GitHub. offline-maps
# was never pushed here, so that a branch that's only local is in the picture.
STORY = [
    H("wt1", 2, "feed-retries", "1 changed file", ("dbb0541",), wt=True),
    H("wt2", 3, "offline-wt", "1 changed file", ("96f9ba8",), wt=True),
    H("wt3", 0, "rate-limits", "3 changed files", ("3231663",), wt=True),
    H("3231663", 0, "rate-limits", "Exempt the status page from rate limits", ("8d522b6",), (("here", "rate-limits", "f"),), here=True),
    H("8d522b6", 0, "rate-limits", "Give each plan its own burst size", ("ac0c9d2",)),
    H("ac0c9d2", 0, "rate-limits", "Count requests per station rather than per key", ("3fc36be",)),
    H("74c7f72", 1, "storm-digest", "Cover the digest with a week of storms", ("d82671e",), (("br", "storm-digest", ""),), local=True),
    H("d82671e", 1, "storm-digest", "Pick the digest's send time from the station", ("c99e207",), (("rm", "storm-digest", "f"),)),
    H("c99e207", 1, "storm-digest", "Roll a day's alerts into a morning digest", ("7af9f44",)),
    H("dbb0541", 2, "feed-retries", "Retry failed feeds with exponential backoff", ("3fc36be",), (("br", "feed-retries", "f"),)),
    H("3fc36be", 0, "main", "Merge pull request #126 from ferncrest/noor/ingest", ("7af9f44", "52ce326"), (("br", "main", ""),)),
    H("52ce326", 2, "merged", "Report queue depth on the status page", ("d941c10",)),
    H("d941c10", 2, "merged", "Pause ingest when the write queue backs up", ("7af9f44",)),
    H("7af9f44", 0, "main", "Fix high water times for stations across the date line", ("bd4d37b",), (("rm", "main", "f"),)),
    H("96f9ba8", 1, "offline-maps", "Show which regions are available offline", ("1ad1123",), (("lo", "offline-maps", ""),), local=True),
    H("1ad1123", 1, "offline-maps", "Bundle the home region's tiles for offline use", ("bd4d37b",), local=True),
    H("bd4d37b", 0, "main", "Correct the swell legend colors in dark mode", ("bc3baa6",)),
    H("94affc6", 1, "tile-cache", "Cover eviction and staleness with tests", ("7b88532",), (("br", "tile-cache", "f"),)),
    H("7b88532", 1, "tile-cache", "Serve chart tiles from the cache while they're fresh", ("bc3baa6",)),
    H("bc3baa6", 0, "main", "Render chart tiles on demand", ("13272e0",)),
    H("13272e0", 0, "main", "Add Darwin and Kodiak to the forecast fixtures", ("end",), (("tg", "v1.4.0", ""),)),
]
# The colors the app gives these lines: each column's own, in turn.
TODAY = {"rate-limits": "pink", "main": "pink", "feed-retries": "green", "offline-wt": "violet", "storm-digest": "sky",
         "merged": "green", "offline-maps": "sky", "tile-cache": "sky", "ring": "sky"}
# Pink for main alone, and a color for each other branch that no line beside it has.
OURS = {"rate-limits": "violet", "main": "pink", "feed-retries": "green", "offline-wt": "sky", "storm-digest": "yellow",
        "merged": "blue", "offline-maps": "sky", "tile-cache": "seafoam"}


def story_badge(style: str, colors: dict[str, str]):
    def draw(r: H, ref) -> str:
        kind, name, state = ref
        marks = mark("github", state, style) if state else ""
        if style == "cloud":
            c = "gray" if kind == "lo" else "sky"
            return badge("br" if kind == "lo" else kind, name, c, marks)
        return badge("br" if kind == "lo" else kind, name, colors[r.lane], marks, lo="lo" if kind == "lo" else "")
    return draw


# ---------------------------------------------------------------- the refs panel

def panel_row(icon: str, name: str, trail: str = "", *, c: str = "", cls: str = "", lo: bool = False, here: bool = False) -> str:
    l = " lo" if lo else ""
    k = f" c-{c}" if c else ""
    ncls = f"n2 pill{l}" if here else f"n2 {cls}"
    return (f'<div class="pr{k}"><span class="ri{" k" if c else ""}{" gh" if cls == "gh" else ""}{l}">{I[icon]}</span>'
            f'<span class="{ncls.replace(" gh", " dim")}">{esc(name)}</span><span class="tr">{trail}</span></div>')


def panel_head(title: str) -> str:
    return f'<div class="sh"><span>{esc(title)}</span><span class="cv">{I["chev"]}</span></div>'


def story_panel(style: str, colors: dict[str, str]) -> str:
    today = style == "cloud"
    c = lambda lane: "sky" if today else colors[lane]
    # The mark takes its row's branch's color when it's tinted.
    f = mark("github", "f", style)
    o = mark("github", "o", style)
    rows = [
        panel_head("Branches"),
        panel_row("work", "feed-retries", f, c=c("feed-retries")),
        panel_row("branch", "main", f"<span>↑3</span>{f}", c=c("main")),
        panel_row("work", "offline-maps", "<span>↑2</span>", c="gray" if today else colors["offline-maps"], lo=not today),
        panel_row("branch", "rate-limits", f, c=c("rate-limits"), here=True),
        panel_row("work", "storm-digest", f"<span>↑1</span>{f}", c=c("storm-digest")),
        panel_row("branch", "tile-cache", f, c=c("tile-cache")),
        panel_head("Only on remotes"),
        panel_row("branch", "noor/queue-depth", o if style != "tint" else f'<span class="c-blue">{o}</span>', cls="gh"),
        panel_head("Remotes"),
    ]
    rm = mark("github", "f", "ink") if not today else mark("github", "f", "cloud")
    rows.append(f'<div class="pr"><span class="ri">{rm}</span><span class="n2">origin</span><span class="ad">github.com/ferncrest/tideline</span></div>')
    return f'<div class="pn">{"".join(rows)}</div>'


def window(style: str, theme: str) -> str:
    colors = TODAY if style == "cloud" else OURS
    c = "sky" if style == "cloud" else colors["rate-limits"]
    top = (f'<div class="wt"><span class="ic">{I["repo"]}</span><b>tideline</b><span class="cv">{I["chev"]}</span><i class="vs"></i>'
           f'<span class="ic k c-{c}">{I["branch"]}</span><b>rate-limits</b>'
           f'<span class="up c-{c}">up to date with {mark("github", "f", style)}origin</span><span class="cv">{I["chev"]}</span></div>')
    return (f'<div class="w2 ui">{top}<div class="wb">{history(STORY, colors, theme, story_badge(style, colors))}'
            f'{story_panel(style, colors)}</div></div>')


WIN_W, WIN_H2 = 880, 44 + 1 + 12 + len(STORY) * RH


def window_board(file: str, title: str, style: str, sub: str) -> Board:
    cells = "".join(f'<div class="th-{t}">{bl.cell(label, sub if t == "d" else "", window(style, t))}</div>'
                    for t, label in (("d", "Dark"), ("l", "Light")))
    w, h = 80 + WIN_W, 34 + 2 * (36 + 12 + WIN_H2) + 36 + 40
    return Board(file, title, w, h, page(title, f'<div class="board th-l" style="width:{w}px;height:{h}px">{cells}</div>', w, h))


# ---------------------------------------------------------------- the marks

HOSTS = [
    ("GitHub", "github.com, and GitHub Enterprise hosts gh is signed in to", "github"),
    ("GitLab", "gitlab.com and hosts that start with gitlab.", "gitlab"),
    ("Bitbucket", "bitbucket.org", "bitbucket"),
    ("Azure DevOps", "dev.azure.com", "azure-devops"),
    ("Any other web host", "such as git.example.org", "globe"),
    ("A server over SSH", "such as a NAS or a bare repository on a box", "server"),
    ("A folder", "a path on this Mac or a mounted drive", "folder"),
    ("Anything else", "a URL Roga can't read, or none", "cloud"),
]


def board_marks() -> Board:
    cols = "250px 120px repeat(4, 230px)"
    out = ['<span></span><span class="gh2">Large</span>'
           '<span class="gh2">In ink<i>tracked here, then not</i></span><span class="gh2">In ink, light</span>'
           '<span class="gh2">In the branch’s color<i>tracked here, then not</i></span><span class="gh2">In the branch’s color, light</span>']
    for name, sub, host in HOSTS:
        out.append(f'<div class="gl">{esc(name)}<i>{esc(sub)}</i></div>')
        out.append(f'<div class="th-d big"><div class="ce ui pad" style="height:52px;justify-content:center">{mark(host, "f", "ink")}</div></div>')
        for style in ("ink", "tint"):
            for t in ("d", "l"):
                a = badge("br", "tides", "violet", mark(host, "f", style))
                b = badge("rm", "tides", "violet", mark(host, "o", style))
                out.append(f'<div class="th-{t}"><div class="ce ui pad" style="height:52px">{a}{b}</div></div>')
    out.append('<div class="gl">The upstream is gone<i>a dashed ring where the mark was</i></div><span></span>')
    for style in ("ink", "tint"):
        for t in ("d", "l"):
            out.append(f'<div class="th-{t}"><div class="ce ui pad" style="height:52px">{badge("br", "tides", "violet", mark("github", "g", style), lo="lo")}</div></div>')
    w = 80 + 250 + 120 + 4 * 230 + 5 * 24
    h = 34 + 36 + 10 + 9 * 62 + 40
    body = (f'<div class="board th-l" style="width:{w}px;height:{h}px">'
            f'<div class="gr" style="grid-template-columns:{cols}">{"".join(out)}</div></div>')
    return Board("Hm-Marks.dc.html", "A mark for each host", w, h, page("A mark for each host", body, w, h))


# ---------------------------------------------------------------- two remotes on one host

def two_marks(opt: str, remote: str, state: str) -> str:
    """origin's or upstream's mark, both on GitHub, under each way to tell them apart."""
    no = " no" if state == "o" else ""
    plain = mark("github", state, "ink")
    if opt == "letter":
        return plain + ('<span class="lt">u</span>' if remote == "upstream" else "")
    if opt == "word":
        return plain + ('<span class="wd">upstream</span>' if remote == "upstream" else "")
    if opt == "fork":
        return f'<span class="m{no}">{I["git-fork"]}</span>' if remote == "origin" else plain
    if opt == "owner":
        return f'<span class="ini{no}">{"P" if remote == "origin" else "F"}</span>'
    if opt == "cats":
        return plain if remote == "origin" else f'<span class="m{no}">{GITHUB_LINE}</span>'
    raise ValueError(opt)


WAYS = [
    ("letter", "A letter after it", "origin’s is bare, upstream’s has a u"),
    ("word", "Its name after it", "only for a remote that isn’t origin"),
    ("fork", "A fork for your fork", "the host’s mark for the original"),
    ("owner", "The owner’s initial", "P for priya-raman, F for ferncrest"),
    ("cats", "Two versions of the cat", "filled for origin, outlined for upstream"),
]


def board_two() -> Board:
    cw = 300
    out = ["<span></span>"] + [f'<span class="gh2">{esc(n)}<i>{esc(s)}</i></span>' for _, n, s in WAYS]

    def line(label: str, sub: str, fn, theme: str, height: int = 40, cls: str = "row") -> None:
        out.append(f'<div class="gl">{esc(label)}{f"<i>{esc(sub)}</i>" if sub else ""}</div>')
        for opt, *_ in WAYS:
            out.append(f'<div class="th-{theme}"><div class="ce ui {cls}" style="height:{height}px">{fn(opt)}</div></div>')

    both = lambda a, b: f'<span class="ms">{a}{b}</span>'
    cases = [
        ("A branch that tracks origin", "", lambda o: badge("br", "rate-limits", "violet", two_marks(o, "origin", "f"))),
        ("A branch that tracks upstream", "and origin has it too",
         lambda o: badge("br", "main", "pink", two_marks(o, "upstream", "f") + two_marks(o, "origin", "o"))),
        ("A branch only upstream has", "", lambda o: badge("rm", "noor/ingest", "blue", two_marks(o, "upstream", "o"))),
    ]
    n = 0
    for theme in ("d", "l"):
        for label, sub, fn in cases:
            line(label if theme == "d" else label + ", light", sub, fn, theme)
            n += 1

    def title_line(o: str) -> str:
        return (f'<span class="ms" style="gap:4px"><b style="font-weight:600">main</b><span style="color:var(--tx2)">2 behind</span>{two_marks(o, "upstream", "f") if o != "word" else mark("github", "f", "ink")}'
                f'<span style="color:var(--tx2)">upstream</span></span>')

    line("After the branch’s name", "in the title row", title_line, "d")

    def remotes(o: str) -> str:
        rows = ""
        for r, ad in (("origin", "github.com/priya-raman/tideline"), ("upstream", "github.com/ferncrest/tideline")):
            m = mark("github", "f", "ink") if o == "word" else two_marks(o, r, "f")
            rows += f'<div class="pr"><span class="ms" style="width:24px">{m}</span><span class="n2">{r}</span><span class="ad">{ad}</span></div>'
        return f'<div class="pl">{rows}</div>'

    line("Remotes in the refs panel", "where the marks are learned", remotes, "d", 64, "")
    w = 80 + 220 + 5 * cw + 5 * 24
    h = 34 + 36 + 10 + (n + 1) * 50 + 74 + 40
    body = (f'<div class="board th-l" style="width:{w}px;height:{h}px">'
            f'<div class="gr" style="grid-template-columns:220px repeat(5,{cw}px)">{"".join(out)}</div></div>')
    return Board("Hm-Two.dc.html", "Two remotes on one host", w, h, page("Two remotes on one host", body, w, h))


# ---------------------------------------------------------------- the default branch

def plain_badge(colors: dict[str, str], today: bool):
    def draw(r: H, ref) -> str:
        kind, name, state = ref
        style = "cloud" if today else "ink"
        return badge(kind, name, "sky" if today else colors[r.lane], mark("github", state, style) if state else "")
    return draw


ON_TOP = [
    H("3231663", 0, "topic", "Exempt the status page", ("8d522b6",), (("here", "rate-limits", "f"),), here=True),
    H("8d522b6", 0, "topic", "Give each plan its own burst size", ("3fc36be",)),
    H("3fc36be", 0, "main", "Merge pull request #126", ("7af9f44",), (("br", "main", "f"),)),
    H("7af9f44", 0, "main", "Fix high water times", ("bd4d37b",)),
    H("bd4d37b", 0, "main", "Correct the swell legend", ("end",)),
]
BESIDE = [
    H("94affc6", 0, "other", "Cover eviction with tests", ("7b88532",), (("br", "tile-cache", "f"),)),
    H("3fc36be", 1, "main", "Merge pull request #126", ("7af9f44",), (("here", "main", "f"),), here=True),
    H("7b88532", 0, "other", "Serve tiles from the cache", ("bd4d37b",)),
    H("7af9f44", 1, "main", "Fix high water times", ("bd4d37b",)),
    H("bd4d37b", 0, "base", "Correct the swell legend", ("end",)),
]


def board_main() -> Board:
    cw = 420
    schemes = [
        ("Today", "a line has its column’s color", {"topic": "pink", "main": "pink", "ring": "sky"},
         {"other": "pink", "main": "sky", "base": "pink", "ring": "sky"}, True),
        ("The default branch is always pink", "and no other line ever is", {"topic": "violet", "main": "pink"},
         {"other": "seafoam", "main": "pink", "base": "pink"}, False),
        ("The default branch is always ink", "so every color is a branch", {"topic": "violet", "main": "ink"},
         {"other": "seafoam", "main": "ink", "base": "ink"}, False),
    ]
    out = ["<span></span>"] + [f'<span class="gh2">{esc(n)}<i>{esc(s)}</i></span>' for n, s, *_ in schemes]
    for theme in ("d", "l"):
        suffix = ", light" if theme == "l" else ""
        for label, sub, rows, pick in (("A branch straight on top of main", "both are in the first column", ON_TOP, 2),
                                       ("main in the second column", "because another branch’s commit is newer", BESIDE, 3)):
            out.append(f'<div class="gl">{esc(label + suffix)}<i>{esc(sub)}</i></div>')
            for s in schemes:
                out.append(f'<div class="th-{theme}"><div class="ce ui">{history(rows, s[pick], theme, plain_badge(s[pick], s[4]))}</div></div>')
    for theme in ("d", "l"):
        out.append(f'<div class="gl">Beside what’s already red{", light" if theme == "l" else ""}<i>main checked out, a conflicted jj bookmark, and a button that deletes</i></div>')
        for s in schemes:
            c = "sky" if s[4] else s[3]["main"]
            style = "cloud" if s[4] else "ink"
            out.append(f'<div class="th-{theme}"><div class="ce ui pad">{badge("here", "main", c, mark("github", "f", style))}'
                       f'{badge("red", "feed-retries??", "pink")}<span class="btn">Delete Branch</span></div></div>')
    hist_h = 5 * RH + 12
    w = 80 + 230 + 3 * cw + 3 * 24
    h = 34 + 36 + 10 + 4 * (hist_h + 10) + 2 * 54 + 40
    body = (f'<div class="board th-l" style="width:{w}px;height:{h}px">'
            f'<div class="gr" style="grid-template-columns:230px repeat(3,{cw}px)">{"".join(out)}</div></div>')
    return Board("Hm-Main.dc.html", "The default branch’s color", w, h, page("The default branch's color", body, w, h))


# ---------------------------------------------------------------- not pushed

LO_WAYS = [
    ("gray", "Gray", "today’s"),
    ("lo", "Faint", "its own color, with the edge half as strong"),
    ("pale", "Pale fill, no edge", "its own color behind the name"),
    ("dash", "Dashed edge", "like the line beside it"),
]


def lo_cell(way: str, theme: str, c: str, name: str, here: bool, pushed: bool) -> str:
    row = [H("a1b2c3d", 0, "x", "Show tides offline" if not pushed else "Give each plan a burst size", ("end",),
             (("here" if here else "br", name, "f" if pushed else ""),), local=not pushed, here=here)]
    color = "gray" if way == "gray" and not pushed else c

    def draw(_r: H, ref) -> str:
        kind, n, state = ref
        return badge(kind, n, color, mark("github", state, "ink") if state else "", lo="" if pushed or way == "gray" else way)

    hist = history(row, {"x": c, "ring": color}, theme, draw, hashes=False, width=244)
    icon = panel_row("branch", name, mark("github", "f", "ink") if pushed else "<span>↑2</span>", c=color, lo=not pushed and way != "gray", here=here)
    if way in ("pale", "dash") and not pushed:
        icon = icon.replace("ri k lo", "ri k")
        if here:
            icon = icon.replace("n2 pill lo", f"b here {way}")
    return f'<div class="ce ui" style="height:76px;gap:0">{hist}{icon}</div>'


def board_faint() -> Board:
    cw = 260
    out = ["<span></span>"] + [f'<span class="gh2">{esc(n)}<i>{esc(s)}</i></span>' for _, n, s in LO_WAYS]
    cases = [
        ("Pushed", "the same in all four", "violet", "rate-limits", False, True),
        ("Never pushed", "its badge, then its row in the panel", "violet", "offline-maps", False, False),
        ("Never pushed, on a yellow line", "the hardest to make faint", "yellow", "offline-maps", False, False),
        ("Pushed, and checked out here", "", "violet", "rate-limits", True, True),
        ("Never pushed, and checked out here", "", "violet", "offline-maps", True, False),
    ]
    for theme in ("d", "l"):
        for label, sub, c, name, here, pushed in cases:
            out.append(f'<div class="gl">{esc(label)}{", light" if theme == "l" else ""}{f"<i>{esc(sub)}</i>" if sub else ""}</div>')
            for way, *_ in LO_WAYS:
                out.append(f'<div class="th-{theme}">{lo_cell(way, theme, c, name, here, pushed)}</div>')
    w = 80 + 240 + 4 * cw + 4 * 24
    h = 34 + 36 + 10 + 10 * 86 + 40
    body = (f'<div class="board th-l" style="width:{w}px;height:{h}px">'
            f'<div class="gr" style="grid-template-columns:240px repeat(4,{cw}px)">{"".join(out)}</div></div>')
    return Board("Hm-Faint.dc.html", "A branch that isn’t pushed", w, h, page("A branch that isn't pushed", body, w, h))


# ---------------------------------------------------------------- boards and notes

def page(title: str, body: str, w: int, h: int) -> str:
    props = json.dumps({"$preview": {"width": w, "height": h}})
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>{esc(title)}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>
{CSS.strip()}
</style>
</helmet>
{body}
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{props}'>
class Component extends DCLogic {{
  renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>
"""


def all_boards() -> list[list[Board]]:
    return [
        [
            window_board("Hm-Today.dc.html", "Today", "cloud", "every badge is sky, whatever its line is"),
            window_board("Hm-Ink.dc.html", "A · The host’s mark in ink (picked)", "ink", "the badge has its line’s color, the mark doesn’t"),
            window_board("Hm-Tint.dc.html", "B · The host’s mark in the branch’s color", "tint", "the badge and the mark both have the line’s color"),
        ],
        [board_main(), board_faint()],
        [board_marks(), board_two()],
    ]


TITLES = [
    "A branch in its line’s color, and a mark for its host",
    "The default branch, and a branch that isn’t pushed",
    "Which mark for which remote",
]
NOTES_JSON = HERE / "notes.json"


def ours(key: str) -> bool:
    """Whether a board or a note on the canvas is one of these."""
    return re.match(rf"([tn])?{PREFIX}([-0-9A-Z]|$)", key) is not None


def layout(rows: list[list[Board]], top: int) -> tuple[dict, dict]:
    words = json.loads(NOTES_JSON.read_text())
    boards: dict[str, dict] = {}
    notes: dict[str, dict] = {}
    y = top
    for index, row_boards in enumerate(rows):
        width = sum(b.w for b in row_boards) + 80 * (len(row_boards) - 1)
        notes[f"t{PREFIX}{index}"] = {"x": 0, "y": y - 520, "text": TITLES[index], "kind": "title1", "maxW": max(width, 2000), "page": PAGE_ID}
        notes[f"n{PREFIX}{index}"] = {"x": 0, "y": y - 340, "w": 1000, "text": words["intros"][index], "page": PAGE_ID}
        if index == 0:
            notes[f"n{PREFIX}Pick"] = {"x": width + 80, "y": y, "w": 640, "text": words["pick"], "page": PAGE_ID, "fill": "green"}
        x = tallest = 0
        for b in row_boards:
            boards[b.file] = {"x": x, "y": y, "w": b.w, "h": b.h, "page": PAGE_ID, "title": b.title}
            notes["n" + re.sub(r"[^A-Za-z0-9]", "", b.file.removesuffix(".dc.html"))] = {
                "x": x, "y": y + b.h + 40, "w": min(b.w, 720), "text": words["boards"][b.file], "page": PAGE_ID,
            }
            x += b.w + 80
            tallest = max(tallest, b.h)
        y += tallest + 40 + 300 + 640
    return boards, notes


# ---------------------------------------------------------------- contrast


def contrast(a: str, b: str) -> float:
    def lum(h: str) -> float:
        v = [c / 255 for c in _rgb(h)]
        v = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def report() -> None:
    for t in ("l", "d"):
        bg = SURFACE[t]
        on = "#ffffff" if t == "l" else "#272822"
        for name, (lm, lt, lf, dm, dt) in LANES.items():
            c, tx, f = (lm, lt, lf) if t == "l" else (dm, dt, DARK_FILL.get(name, dm))
            k = FAINT[t]
            faint_fill = mix(c, bg, k["f"])
            click.echo(f"{t} {name:8} line {contrast(c, bg):5.2f}  name {contrast(tx, bg):5.2f}  on fill {contrast(on, f):5.2f}  "
                       f"faint name {contrast(mix(tx, bg, k['n']), bg):5.2f}  faint icon {contrast(mix(c, bg, k['i']), bg):5.2f}  "
                       f"faint edge {contrast(mix(c, bg, k['e']), bg):5.2f}  name on faint fill {contrast(tx, faint_fill):5.2f}")


@click.command()
@click.option("--out", "out", type=click.Path(file_okay=False, path_type=Path), required=True, help="The folder that holds project/.")
@click.option("--canvas", "canvas", type=click.Path(dir_okay=False, exists=True, path_type=Path), help="A canvas.json to add the page to.")
@click.option("--contrast", "show_contrast", is_flag=True, help="Print the contrast of each color.")
def main(out: Path, canvas: Path | None, show_contrast: bool) -> None:
    """Write the boards, and optionally merge them into a canvas.json."""
    rows = all_boards()
    project = out / "project"
    project.mkdir(parents=True, exist_ok=True)
    for b in (b for r in rows for b in r):
        (project / b.file).write_text(b.html)
        click.echo(f"{b.file}  {b.w}×{b.h}  {len(b.html) // 1024} KB")
    if show_contrast:
        report()
    if canvas:
        data = json.loads(canvas.read_text())
        if not any(p["id"] == PAGE_ID for p in data["pages"]):
            raise click.ClickException(f"The canvas has no page {PAGE_ID}")
        data["boards"] = {k: v for k, v in data["boards"].items() if not ours(k)}
        data["notes"] = {k: v for k, v in data["notes"].items() if not ours(k)}
        bottom = max(v["y"] + v["h"] for v in data["boards"].values() if v.get("page") == PAGE_ID)
        boards, notes = layout(rows, bottom + 1400)
        data["boards"] |= boards
        data["notes"] |= notes
        data["order"] = [f for f in data["order"] if f in data["boards"]] + [f for f in boards if f not in data["order"]]
        canvas.write_text(json.dumps(data, ensure_ascii=False, indent=2))
        click.echo(f"Merged {len(boards)} boards and {len(notes)} notes into {canvas}")


if __name__ == "__main__":
    main()
