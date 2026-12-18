# /// script
# requires-python = ">=3.11"
# dependencies = ["click>=8.1"]
# ///
"""Draws boards for making the message box stand out from the files under it.

Since decision 189 the message sits at the top of the pane beside history,
on the same white as the files, with only a line between the two. These
boards compare four ways to draw its edge, at rest and with the cursor in it,
and draw Describe as a split button shaped like Commit.

    uv run docs/design/message-box/boards.py --out /path/to/root --canvas /path/to/root/project/canvas.json

The canvas has as many pages as it can hold, so the boards go on the Commit
box page, under its own rows. Only `Mb-` boards and `tMb`/`nMb` notes are
replaced. The window, the graph and the files come from the Changes and
Workspace generators.
"""

from __future__ import annotations

import importlib.util
import json
import re
import sys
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


ch = _load("changes_boards", HERE.parent / "changes" / "boards.py")
wk, td = ch.wk, ch.td
esc, icon, ib, Board = wk.esc, wk.icon, wk.ib, wk.Board

PAGE_ID = "commitbox"
OWN = re.compile(r"^(Mb-|tMb|nMb)")
W, H, SIDE, GRAPH = wk.W, wk.H, wk.SIDE, ch.GRAPH
CROP_W, CROP_H = W - SIDE, 392
FILES, COMMITTED = td.FEED, td.TIDES
N = len(FILES)
PLACEHOLDER = f"Describe the changes in {N} files"
SUBJECT, BODY = ch.SUBJECT, ch.BODY
COMMIT_ALL = "Stage All and Commit"

LOOKS = {"t": "Today", "a": "A · Outlined", "b": "B · Raised", "c": "C · Gray well", "d": "D · Warm tint"}


# ---------------------------------------------------------------- styles

CSS = r"""
.w{--ring:rgba(201,68,2,.62);--halo:rgba(201,68,2,.13);--restsh:0 0 0 1px rgba(0,0,0,.055),0 1px 2px rgba(0,0,0,.05),0 4px 12px rgba(0,0,0,.06);--liftsh:0 0 0 1px rgba(0,0,0,.07),0 3px 6px rgba(0,0,0,.06),0 12px 28px rgba(0,0,0,.13);--well:#f2f2f1;--welloff:#e3e3e1;--tint:#fdf8f5;--tintf:#fcf0e8;--tintl:rgba(201,68,2,.2);--tintlf:rgba(201,68,2,.55);--raised:#fff}
.w.dk{--ring:rgba(240,129,63,.7);--halo:rgba(240,129,63,.17);--restsh:0 0 0 1px rgba(255,255,255,.07),0 2px 10px rgba(0,0,0,.4);--liftsh:0 0 0 1px rgba(255,255,255,.1),0 12px 30px rgba(0,0,0,.6);--well:#2d2d2d;--welloff:#3c3c3c;--tint:#2a2522;--tintf:#322823;--tintl:rgba(240,129,63,.24);--tintlf:rgba(240,129,63,.6);--raised:#2a2a2a}
.mbw{flex:none;position:relative;border-bottom:1px solid var(--line);background:var(--bg)}
.mbw .mb{position:relative}
.mbw .mtx{min-height:64px;padding:12px 14px 4px;cursor:text}
.mbw .ph0{position:relative;color:var(--tx2)}
.mbw .mrow{height:42px;padding:0 7px 0 6px}
.mbw .mrow .go{margin-left:3px}
.caret{display:inline-block;width:1.5px;height:17px;background:var(--tx);vertical-align:-4px;margin-left:1px;border-radius:1px}
.ph0 .caret{position:absolute;left:-1px;top:0;margin:0}
.mbw.oa,.mbw.ob,.mbw.oc{padding:10px}
.mbw.oa .mb{border:1px solid var(--dedge);border-radius:12px;background:var(--bg);transition:border-color .15s ease-out,box-shadow .15s ease-out}
.mbw.oa.f .mb{border-color:var(--ring);box-shadow:0 0 0 3px var(--halo)}
.mbw.oa.wr .mb{border-color:var(--act);box-shadow:none}
.mbw.oa .mtx,.mbw.ob .mtx,.mbw.oc .mtx{padding:11px 13px 4px}
.mbw.oa .mrow,.mbw.ob .mrow,.mbw.oc .mrow{padding:0 6px 0 5px}
.mbw.ob{padding-bottom:12px}
.mbw.ob .mb{border-radius:12px;background:var(--raised);box-shadow:var(--restsh);transition:box-shadow .18s ease-out,transform .18s ease-out}
.mbw.ob.f .mb{box-shadow:var(--liftsh);transform:translateY(-1px)}
.mbw.oc .mb{border:1px solid transparent;border-radius:12px;background:var(--well);transition:background .15s ease-out,border-color .15s ease-out}
.mbw.oc.f .mb{background:var(--bg);border-color:var(--edge)}
.mbw.oc .go.off{background:var(--welloff)}.mbw.oc .go.off>.cv{border-left-color:var(--bg)}.mbw.oc.f .go.off{background:var(--card)}
.mbw.oc .dsc{box-shadow:inset 0 0 0 1px var(--edge)}.mbw.oc .dsc>.cv{border-left-color:var(--edge)}
.mbw.od{background:var(--tint);border-bottom-color:var(--tintl);transition:background .15s ease-out,border-color .15s ease-out}
.mbw.od.f{background:var(--tintf);border-bottom-color:var(--tintlf)}
.mbw.od .dsc{background:transparent}
@media (prefers-reduced-motion:reduce){.mbw .mb,.mbw.od{transition:none}.mbw.ob.f .mb{transform:none}}

.w .dsc{display:flex;align-items:stretch;height:28px;border-radius:8px;box-shadow:inset 0 0 0 1px var(--dedge);font-size:12.5px;flex:none;color:var(--tx);overflow:hidden;background:var(--bg)}
.w .dsc>button{display:flex;align-items:center;gap:6px;padding:0 11px 0 9px}
.w .dsc>button.nl{padding-left:11px}
.w .dsc>.cv{padding:0 7px;border-left:1px solid var(--dedge)}
.w .dsc svg.i{color:var(--tx)}
.w .dsc>.cv svg.i{color:var(--tx2)}
.w .dsc>button:hover,.w .dsc.hw>.dw,.w .dsc.hc>.cv,.w .dsc.open>.cv{background:var(--hov)}
.w .dsc.lit,.w .dsc:hover{box-shadow:inset 0 0 0 1px var(--act)}
.w .dsc.lit>.cv,.w .dsc:hover>.cv{border-left-color:var(--act)}
.w .dsc0{display:flex;align-items:stretch;height:28px;border-radius:8px;font-size:12.5px;flex:none}
.w .dsc0>button{display:flex;align-items:center;padding:0 11px}
.w .dsc0>.dmk{padding:0 7px;border-left:1px solid transparent}
.w .dsc0>.dmk svg.i{color:var(--tx)}
.w .dsc0.up,.w .dsc0:hover{background:var(--card);box-shadow:inset 0 0 0 1px var(--act)}
.w .dsc0.up>.dmk,.w .dsc0:hover>.dmk{border-left-color:var(--line)}
.w .dsc0>button:hover{background:var(--hov)}
.w .dsc0.hm>.dmk{background:var(--hov)}
.w .dsc0.cust>.dmk svg.i{color:var(--tx2)}

.msheet{padding:40px 36px 44px;display:grid;grid-template-columns:230px 560px 560px;column-gap:44px;row-gap:22px;align-items:start;background:var(--bg)}
.msheet .mhd{font-size:13px;font-weight:600;color:var(--tx2)}
.msheet .mlb{padding-top:6px;display:flex;flex-direction:column;gap:3px}
.msheet .mlb b{font-weight:600}
.msheet .mlb span{color:var(--tx2);font-size:12px;line-height:16px}
.cell{position:relative;border:1px solid var(--line);border-radius:10px;background:var(--bg)}
.cell.narrow{width:400px}
.cell.tall{height:300px}
.apop{position:absolute;top:40px;width:400px;background:var(--bg);border:1px solid var(--dedge);border-radius:12px;box-shadow:var(--psh);z-index:8;font-size:13px}
.apop .aph{font-weight:600;padding:13px 16px 8px}
.apop .acs{display:flex;flex-direction:column;gap:6px;padding:0 10px}
.w .apop .ac{display:flex;align-items:center;gap:10px;height:46px;padding:0 12px;border-radius:9px;border:1px solid var(--line);text-align:left;width:100%}
.w .apop .ac.on{border-color:var(--tx)}
.apop .ac .nm{display:flex;flex-direction:column;gap:1px;flex:1}
.apop .ac .nm b{font-weight:500}
.apop .ac .nm span{font:11.5px ui-monospace,"SF Mono",Menlo,monospace;color:var(--tx2)}
.apop .an{padding:10px 16px 14px;color:var(--tx2);font-size:12.5px}
.mnote{padding:10px 14px 0;color:var(--tx2);font-size:12px}
.w .f1,.w .f2{display:block;width:100%;border:0;outline:0;background:none;color:inherit;font:inherit;padding:0;margin:0;resize:none}
.w .f1{font-weight:600;height:20px}.w .f2{height:40px;margin-top:6px;line-height:18px}
.w .f1::placeholder{color:var(--tx2);opacity:1;font-weight:400}.w .f2::placeholder{color:var(--tx2);opacity:1}
.w button:focus-visible{outline:2px solid var(--blue);outline-offset:-2px}
.w .mbw .f1,.w .mbw .f2{caret-color:var(--tx)}
.shut{position:absolute;inset:0;z-index:7}
.w{--tintb:rgba(201,68,2,.24)}.w.dk{--tintb:rgba(240,129,63,.3)}
.ag2{display:flex;align-items:center;gap:7px;min-width:0;font-size:12px;white-space:nowrap;color:var(--tx2)}
.ag2 .aw{flex:0 1 auto}
.ag2 .ago{flex:none;color:var(--tx2);font-variant-numeric:tabular-nums}
.ag2 svg.i.bad{width:14px;height:14px;stroke-width:2;color:var(--del)}
.ag2 .more{flex:none;height:18px;padding:0 6px;border-radius:9px;background:var(--card);font-size:11px;display:flex;align-items:center;color:var(--tx)}
.ag2>svg.i.xxs{color:var(--tx2);margin-left:-2px}
.mbw.oa.hastab{padding-top:0}
.w .atab{display:flex;width:max-content;max-width:calc(100% - 24px);height:28px;margin:8px 0 -1px 12px;padding:1px 11px 0 10px;position:relative;z-index:1;border:1px solid var(--dedge);border-bottom:0;border-radius:9px 9px 0 0;background:var(--bg);transition:border-color .15s ease-out,box-shadow .15s ease-out}
.mbw.oa.f .atab{border-color:var(--ring);box-shadow:0 0 0 3px var(--halo);clip-path:inset(-4px -4px 0 -4px)}
.mbw.oa.wr .atab{border-color:var(--act)}
.mbw.oa.tn .atab{background:var(--tint);border-color:var(--tintb)}
.atop{padding:10px 13px 0}
.mbw .atop+.mtx{padding-top:6px;min-height:58px}
.adrw{display:flex;align-items:center;margin:-1px 14px 0;height:28px;padding:0 11px 1px 10px;border:1px solid var(--dedge);border-top:0;border-radius:0 0 9px 9px;background:var(--fh);position:relative}
.arow{flex:1 1 0;min-width:0;display:flex;margin-left:2px}
.pst{height:36px;flex:none;display:flex;align-items:center;padding:0 12px;border-bottom:1px solid var(--line);background:var(--bg)}
.pst .ag2{font-size:12.5px;flex:1;min-width:0}
.mbw.oa.tn .mb{background:var(--tint);border-color:var(--tintb)}
.mbw.oa.tn.f .mb{background:var(--tintf);border-color:var(--ring)}
.mbw.oa.tn .dsc{background:transparent}
.msheet.ag{grid-template-columns:230px 660px 660px}
.cell.n400{width:400px}
.w .bx{background:var(--bg)}
.w .bx.on{background:var(--bg);border-color:var(--act);color:var(--act)}
.w .bx.part{background:var(--bg);border-color:var(--edge);color:var(--act)}
.w .tb .dt{width:1px;height:14px;background:rgba(0,0,0,.18);margin:0 4px 0 1px;flex:none}.w.dk .tb .dt,.w .dk .tb .dt{background:rgba(255,255,255,.18)}
.w .tb .stg{color:var(--act);font-weight:500}
.w .tb .stp{display:inline-flex;align-items:center;height:20px;padding:0 7px;margin-left:2px;border-radius:6px;background:var(--halo);color:var(--act);font-weight:500;font-size:12px}
.w .mrow .stl{display:inline-flex;align-items:center;gap:5px;height:28px;padding:0 8px;color:var(--act);font-weight:500;white-space:nowrap}
.w .mrow .stl svg.i{width:13px;height:13px;stroke-width:2.6}
.mb>.apop{top:calc(100% + 6px)}
"""


# ---------------------------------------------------------------- the box

AGENT = {"claude": icon("claude", "s"), "codex": icon("codex", "s")}
CARET = '<span class="caret"></span>'


def title_row() -> str:
    return (f'<div class="trow"><button class="tab" type="button" style="font-weight:600">{icon("folder-git-2")}tideline{icon("chevron-down", "xs")}</button><span class="vs"></span>'
            f'<button class="tab" type="button" style="gap:6px">{icon("git-branch", "xs")}feed-retries{icon("chevron-down", "xs")}</button>'
            f'<button class="sync act" type="button" aria-label="Push 1 commit">↑1</button>{ib("fetch", "Fetch from origin")}'
            '<span class="sp"></span>' + ib("arrow-up-down", "Order of history") + ib("user", "Who commits go out as") + ib("search", "Go to a branch, tag or stash") + "</div>")


AGENTS = {
    "work": ("Run the feed tests", "3 min"),
    "wait": ("Approval required: npm run test:feeds", "4 min"),
    "done": ("The feed tests pass, and a feed now gives up after five tries", "1 min"),
    "fail": ("Stopped with an error", "5 min"),
}
AGENT_CLS = {"work": "shim", "wait": "warn", "done": "mu", "fail": "red"}


def agent_mark(kind: str) -> str:
    return icon("circle-x", "bad") if kind == "fail" else wk.mark(kind)


def agent_bits(kind: str, more: str = "", words: str | None = None) -> str:
    """What the worktree's agent is doing, with its mark and how long, as
    history's row and the sidebar say it (decisions 51 and 181)."""
    said, ago = AGENTS[kind]
    words = words or said
    extra = f'<span class="more">{more}</span>' if more else ""
    chev = icon("chevron-down", "xxs") if kind == "wait" else ""
    return f'<span class="ag2">{agent_mark(kind)}<span class="fade aw {AGENT_CLS[kind]}">{esc(words)}</span>{extra}<span class="ago">{ago}</span>{chev}</span>'


def live_label(kind: str | None) -> str:
    if not kind:
        return f'<span class="mu">{N} changed files</span>'
    words, ago = AGENTS[kind]
    return (f'<span class="mu" style="flex:none">{N} changed files</span><span class="vs" style="margin:0 3px"></span>{agent_mark(kind)}'
            f'<span class="fade {AGENT_CLS[kind]}" style="flex:1 1 0">{esc(words)}</span><span class="mu num" style="font-size:12px;width:40px;text-align:right;flex:none">{ago}</span>')


def history_rows(agent: str | None = None, live: str | None = None) -> list:
    rows = wk.history_rows(False)
    rows[0].live = live if live is not None else live_label(agent)
    return rows


def graph(selected: str = "w-feed", count: int = 32, agent: str | None = None) -> str:
    return f'<div class="mid" style="flex:none;width:{GRAPH}px"><div class="hist grow">{wk.history(history_rows(agent), selected, False, count)}</div></div>'


def describe_today(words: str = "Describe All", state: str = "", custom: bool = False) -> str:
    """Today's Describe, from decision 192: the words, then the agent's icon,
    which opens the picker. A custom agent is named in the words instead."""
    mark = icon("chevron-down", "xxs") if custom else icon("claude", "s")
    cls = " ".join(x for x in ("dsc0", state, "cust" if custom else "") if x)
    return (f'<span class="{cls}"><button class="dw" type="button">{words}</button>'
            f'<button class="dmk" type="button" aria-label="Choose the agent">{mark}</button></span>')


def describe_split(words: str = "Describe All", state: str = "", logo: str | None = "claude") -> str:
    """The new Describe: the agent's icon and the words run the agent, and the
    chevron past the thin line opens the picker, as Commit's opens its menu."""
    lg = AGENT[logo] if logo else ""
    return (f'<span class="dsc {state}"><button class="dw{"" if logo else " nl"}" type="button">{lg}{words}</button>'
            f'<button class="cv" type="button" aria-label="Choose the agent">{icon("chevron-down", "xxs")}</button></span>')


def stop() -> str:
    return f'<button class="tl on" type="button">{icon("claude", "s")}Stop<span class="mu num">4 s</span></button>'


def undo() -> str:
    return f'<button class="tl" type="button">{icon("undo-2", "s")}Undo</button>'


def button_row(describe: str, commit: str = COMMIT_ALL, off: bool = True, before: str = "", mid: str = "", left: str = "") -> str:
    gap = f'<span class="vs"></span><span class="arow">{mid}</span>' if mid else '<span class="sp"></span>'
    return f'<div class="tools mrow">{ch.MODE}{ch.SHIELD}{left}{gap}{before}{describe}{ch.go(commit, off)}</div>'


BARS = '<div class="txt mtx"><div class="bars"><i style="width:70%"></i><i style="width:92%"></i><i style="width:56%"></i></div></div>'


def text(has: bool, focused: bool) -> str:
    if has:
        return (f'<div class="txt mtx"><div class="sj"><span>{SUBJECT}</span><span class="n">{len(SUBJECT)}</span></div>'
                f'<div class="bd">{BODY}{CARET if focused else ""}</div></div>')
    return f'<div class="txt mtx"><div class="ph0">{CARET if focused else ""}{PLACEHOLDER}</div></div>'


def box(look: str, state: str, agent: str | None = None, place: str = "tab", tint: bool = False, more: str = "", writing: bool = False,
        short: bool = False, said: str | None = None, commit: str | None = None, left: str = "", some: bool = False) -> str:
    """`state` is rest (empty), focus (empty, cursor in it), typing or written
    (words in it, the cursor elsewhere). `agent` is what the worktree's agent
    is doing, said at `place`: a tab on the box, a line inside it, a drawer
    under it, in its row, or the strip over the pane."""
    has = state in ("typing", "written")
    focused = state in ("focus", "typing")
    words = "Rewrite" if has else "Describe" if short or some else "Describe All"
    d = stop() if writing else describe_today(words) if look == "t" else describe_split(words, logo=None if short else "claude")
    bits = agent_bits(agent, more, said) if agent else ""
    at = lambda where: bits if agent and place == where else ""
    tab = f'<button class="atab" type="button">{bits}</button>' if at("tab") else ""
    top = f'<div class="atop">{bits}</div>' if at("line") else ""
    drawer = f'<div class="adrw">{bits}</div>' if at("drawer") else ""
    strip = f'<div class="pst">{bits}</div>' if at("strip") else ""
    cls = f"mbw o{look}" + (" f" if focused else "") + (" hastab" if tab else "") + (" tn" if tint else "") + (" wr" if writing else "")
    body = BARS if writing else text(has, focused)
    return strip + f'<div class="{cls}">{tab}<div class="mb">{top}{body}{button_row(d, commit or ("Commit" if short else COMMIT_ALL), off=not has or writing, mid=at("row"), left=left)}</div>{drawer}</div>'


def files(of=FILES, check: str | None = "") -> str:
    return "".join(ch.block(f, check, is_open=False) for f in of)


def pane(look: str, state: str, **kw) -> str:
    return box(look, state, **kw) + ch.toolbar(FILES, "") + f'<div class="files">{files()}</div>'


# ---------------------------------------------------------------- boards


def plain(file: str, title: str, body: str, w: int, h: int, note: str, dark: bool = False, script: str | None = None, props: dict | None = None) -> Board:
    if script is None:
        script = wk.PLAIN_SCRIPT if not dark else wk.PLAIN_SCRIPT.replace("this.props.dark ?", "(this.props.dark ?? true) ?")
    html = wk.page(title, body, w, h, script, ch.CSS + CSS, dark=dark)
    if props:
        html = html.replace("data-props='{", "data-props='" + json.dumps(props)[:-1] + ", ", 1)
    return Board(file, title, w, h, html, interactive=script is not None and "setState" in script, note=note)


def crop(file: str, title: str, look: str, state: str, note: str, **kw) -> Board:
    inner = f'<div class="main">{title_row()}<div style="flex:1;min-height:0;display:flex">{graph(agent=kw.get("agent"))}<div class="pane bl">{pane(look, state, **kw)}</div></div></div>'
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{CROP_W}px;height:{CROP_H}px">{inner}</div></div>'
    return plain(file, title, body, CROP_W, CROP_H, note)


def window(file: str, title: str, look: str, state: str, note: str, dark: bool = False) -> Board:
    inner = ch.frame(title_row(), graph(), pane(look, state))
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{W}px;height:{H}px">{inner}</div></div>'
    return plain(file, title, body, W, H, note, dark)


ROW_NOTES = {
    "rest": {
        "t": "Today. No edge, so the placeholder reads like a caption over the files, and the buttons like the files' own.",
        "a": "A 1-point border with 12-point corners, 10 points in from the pane's sides, around the text and its buttons together, the way an agent's prompt is drawn. Every Mac text field has an edge, so it asks for typing without a word. It reverses part of decision 98, which dropped the card when the box sat at the foot of the panel and the panel's edges framed it. Over a list of the same white, nothing does.",
        "b": "No border, a soft shadow instead, so the card sits above the pane rather than in it. In Roga only popovers and cards that open from something cast a shadow, so this one may read as something you can close.",
        "c": "A gray well that turns white when you click into it, the way filled fields do. But Roga's gray already means disabled, as on Commit with no message, so Commit needs a darker gray here to show at all.",
        "d": "The band takes a trace of Commit's orange, with no card. It's the smallest change and ties the box to Commit, but tints mean warnings elsewhere in Roga, and a band of color competes with the one orange button.",
    },
    "focus": {
        "t": "Today. Only the cursor changes, which is the “mutes into a white thing” moment.",
        "a": "The border turns Commit's orange, with a pale ring of it outside: the color of what comes next. It's the only change, and it shows from across the window.",
        "b": "The card rises: its shadow grows and it moves up a point. It's easy to miss once it's up, since nothing else in the pane has a shadow to compare it with.",
        "c": "The well turns white with a gray edge. The switch from gray to white is the signal, so it's clear as it happens and quiet after.",
        "d": "The tint deepens and its line turns orange.",
    },
    "written": {
        "t": "Today. With words in it the box is easier to find, but the buttons still run into the files' row.",
        "a": "Back to the gray border. Commit is the only orange.",
        "b": "The shadow keeps the box apart from the files, with or without words.",
        "c": "Gray again, with the words dark on it.",
        "d": "The tint stays, under the orange Commit.",
    },
}

ROW_FILES = {"rest": "Rest", "focus": "Focus", "written": "Written"}


def board_today() -> Board:
    return window("Mb-Today.dc.html", "Today", "t", "rest",
                  f"Today, at 1440 by 900, right after a click on “{N} changed files”. The row in history is gray and has its ring, so it reads as picked. The pane it opens is white from the title row down, and the message, its buttons and the files' row run together.")


def row_of(state: str) -> list[Board]:
    out = []
    for look, name in LOOKS.items():
        file = f"Mb-{ROW_FILES[state]}-{'Today' if look == 't' else look.upper()}.dc.html"
        out.append(crop(file, name + (" (the one I'd pick)" if look == "a" and state == "rest" else ""), look, state, ROW_NOTES[state][look]))
    return out


def board_full(dark: bool) -> Board:
    if dark:
        return window("Mb-A-Dark.dc.html", "A · Typing, dark", "a", "typing",
                      "The same in the dark appearance. The ring uses the dark appearance's lighter orange, and the border its lighter gray.", dark=True)
    return window("Mb-A-Typing.dc.html", "A · Typing", "a", "typing",
                  "A while you type, at 1440 by 900. The box is the only thing in the pane with an edge and the only thing with Commit's color around it.")


# ---------------------------------------------------------------- Describe up close


def agent_popover(right: int) -> str:
    return (f'<div class="apop" style="right:{right}px"><div class="aph">Default agent</div><div class="acs">'
            f'<button class="ac on" type="button">{icon("claude", "s")}<span class="nm"><b>Claude Code</b><span>claude</span></span>{icon("check", "s")}</button>'
            f'<button class="ac" type="button">{icon("codex", "s")}<span class="nm"><b>Codex</b><span>codex</span></span></button></div>'
            '<div class="an">Selection saved automatically. Resolve and Fix use the same agent.</div></div>')


def sheet_rows() -> list[tuple[str, str, str, str, str]]:
    """Each row: the label, its line, today's row, the new row, and the cell's class."""
    T, S = describe_today, describe_split
    return [
        ("Nothing staged", "An empty message, so Commit can't run yet.", button_row(T()), button_row(S()), ""),
        ("The pointer on the words", "A click runs the agent shown.", button_row(T(state="up")), button_row(S(state="hw lit")), ""),
        ("The pointer on the agent", "Today's icon, and the new chevron.", button_row(T(state="up hm")), button_row(S(state="hc lit")), ""),
        ("Choosing the agent", "The same picker, under what opened it.",
         button_row(T(state="up hm")) + agent_popover(178), button_row(S(state="open lit")) + agent_popover(178), "tall"),
        ("Some files staged", "Describe reads what Commit would take.", button_row(T("Describe"), "Commit 2 Files"), button_row(S("Describe"), "Commit 2 Files"), ""),
        ("Words in the box", "Describe becomes Rewrite.", button_row(T("Rewrite"), off=False), button_row(S("Rewrite"), off=False), ""),
        ("An agent writing", "Stop takes Describe's place, as today.", button_row(stop()), button_row(stop()), ""),
        ("After it wrote", "Undo comes before Rewrite.", button_row(T("Rewrite"), off=False, before=undo()), button_row(S("Rewrite"), off=False, before=undo()), ""),
        ("A custom agent", "No icon, so the words name it.", button_row(T("Describe All with Aider", custom=True)), button_row(S("Describe All with Aider", logo=None)), ""),
        ("Short of room", "At 400 points. The icon goes, and the chevron stays.",
         button_row(T("Describe").replace(f'<button class="dmk"', '<button class="dmk" style="display:none"'), "Commit"),
         button_row(S("Describe", logo=None), "Commit"), "narrow"),
    ]


def board_describe(dark: bool) -> Board:
    cells = ['<div></div><div class="mhd">Today</div><div class="mhd">As a split button</div>']
    for label, line, today, new, cls in sheet_rows():
        cells.append(f'<div class="mlb"><b>{label}</b><span>{line}</span></div>'
                     f'<div class="cell {cls}"><div class="mbw ot" style="border:0;background:none">{today}</div></div>'
                     f'<div class="cell {cls}"><div class="mbw ot" style="border:0;background:none">{new}</div></div>')
    w, h = 36 * 2 + 230 + 560 * 2 + 44 * 2, 1060
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{w}px;height:{h}px;display:block"><div class="msheet">{"".join(cells)}</div></div></div>'
    if dark:
        return plain("Mb-Describe-Dark.dc.html", "Describe, dark", body, w, h, "The same in the dark appearance.", dark=True)
    return plain("Mb-Describe.dc.html", "Describe as a split button", body, w, h,
                 "This undoes part of decision 192, which put the icon after the words so that the icon itself opened the picker. With a line before the chevron, the two halves read as two targets the way Commit's do, which was 192's reason for moving the icon. Short of room, the icon goes and the chevron stays, so the agent can still be chosen from the row, which 192 couldn't keep. Resolve, Fix and Try Again would take the same shape.")


# ---------------------------------------------------------------- An agent at work, around A

PLACES = [
    ("tab", "Tab", "A tab on the box (the one I'd pick)",
     "A tab rises from the box's top edge with the agent's mark, what it's doing and for how long, as history's row says it. It's outside the text, so it never moves what you type, and it reads as the box's own. With the cursor in the box the orange ring goes round the tab too. It costs 26 points over the box."),
    ("line", "Line", "A line inside the box",
     "The same words on a line inside the border, over the text, where the box puts a warning or a failure today. It's the simplest to build, but it takes the place the box's sentences about the commit use, and it pushes the text down 22 points."),
    ("drawer", "Drawer", "A drawer under the box",
     "A drawer hangs from the box's bottom edge, the way the composer's strip sat under its card. The top of the box stays for writing, but the drawer sits between Commit and the files, where the eye goes next."),
    ("row", "Row", "In the box's row",
     "In the box's row, after the shield, where it costs no height. The row is nearly full at an ordinary width, so the words fade early, and when the row is short of room they'd go first."),
    ("strip", "Strip", "The strip over the pane",
     "The strip over the pane says it, as it already does for an agent that waits. It needs nothing new, but it's over the box rather than part of it, and it moves the box down 36 points."),
]


def row_agent() -> list[Board]:
    return [crop(f"Mb-Agent-{name}.dc.html", title, "a", "rest", note, agent="work", place=place) for place, name, title, note in PLACES]


def board_tab_states() -> Board:
    """Every state of the tab, in both appearances."""
    states = [
        ("Working", "Its words shimmer, as in history's row.", lambda: box("a", "rest", "work"), ""),
        ("With the cursor in the box", "The ring goes round the tab too.", lambda: box("a", "focus", "work"), ""),
        ("Waiting for you", "A click opens its sessions, as the branch's popover does.", lambda: box("a", "rest", "wait"), ""),
        ("Finished", "The first line of its reply, for as long as history's row has it.", lambda: box("a", "written", "done"), ""),
        ("Stopped with an error", "", lambda: box("a", "rest", "fail"), ""),
        ("Two sessions", "The one that needs you most, and how many more.", lambda: box("a", "rest", "wait", more="+1"), ""),
        ("Describe writing too", "The border carries the light while the message is written.", lambda: box("a", "rest", "work", writing=True), ""),
        ("A narrow pane", "At 400 points the words fade, and the time stays.",
         lambda: box("a", "rest", "work", short=True, said="Read src/feeds/ingest.ts and the retry tests that cover it"), "n400"),
    ]
    cells = ['<div></div><div class="mhd">Light</div><div class="mhd">Dark</div>']
    for label, line, draw, cls in states:
        inner = draw()
        cells.append(f'<div class="mlb"><b>{label}</b><span>{line}</span></div>'
                     f'<div class="cell {cls}">{inner}</div>'
                     f'<div class="w dk" style="color:var(--tx)"><div class="cell {cls}">{inner}</div></div>')
    w, h = 36 * 2 + 230 + 660 * 2 + 44 * 2, 1540
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{w}px;height:{h}px;display:block"><div class="msheet ag">{"".join(cells)}</div></div></div>'
    return plain("Mb-Agent-States.dc.html", "The tab in every state", body, w, h,
                 "It says one thing at a time, in the order the sidebar uses: an agent that waits, then one that stopped with an error, then one working or finished. While the uncommitted row is selected the tab says a waiting agent, so the strip over the pane doesn't have to repeat it. While Describe writes, the box's border carries the agent's light and the tab keeps saying what the session in the worktree is doing.")


def tint_row() -> list[Board]:
    return [
        crop("Mb-Tint-Rest.dc.html", "A, tinted", "a", "rest",
             "D's tint inside A's box, with a warm border. The buttons keep their room inside the edge, and the band around the box stays white, so the tint reads as the field rather than as a warning across the pane.", tint=True),
        crop("Mb-Tint-Focus.dc.html", "A, tinted, with the cursor in it", "a", "focus",
             "With the cursor in it the tint deepens and the orange ring comes on. At rest it already has color, so the change when you click in is smaller than plain A's.", tint=True),
        crop("Mb-Tint-Agent.dc.html", "A, tinted, with an agent at work", "a", "rest",
             "The tab takes the same tint.", tint=True, agent="work", place="tab"),
    ]


# ---------------------------------------------------------------- How many are staged

STAGED_WAYS = [
    ("today", "Today", "Today: only Commit says it",
     "Commit says Commit 2 Files once something is staged, and the placeholder says how many staged files Describe would read. The row over the files says only how many changed, so the checks you tick and the number they change are a pane apart."),
    ("words", "Words", "In the files' row, in orange (the one I'd pick)",
     "The row over the files says 2 staged after the lines and a thin line, in Commit's orange, right above the checks you're ticking. The checks are that orange too (decision 191), so the words, the checks and Commit read as one thing. It's words with their number, so it doesn't read as a badge, and it takes no room the row doesn't have."),
    ("pill", "Pill", "In the files' row, as a pill",
     "The same words on a pale orange pill. It stands out more, but a filled shape with a number in it reads as a badge, and the row has none elsewhere."),
    ("row", "Row", "In the box's row",
     "In the box's row, after the shield, with the check that stages. It's next to Commit, but Commit already says Commit 2 Files right there, and the row is nearly full at an ordinary width, so the words would be the first to go."),
]


def files_bar(how: str, staged: int, lines: bool = True) -> str:
    """The row over the files, with the select-all check for `staged` of the
    files, and the count said the way `how` says it."""
    plus, minus = td.totals(FILES)
    pm = f'<span class="plus num">+{plus}</span><span class="minus num">−{minus}</span>' if lines else ""
    words = "all staged" if staged == N else f"{staged} staged"
    extra = ""
    if staged and how == "words":
        extra = f'<span class="dt"></span><span class="stg">{words}</span>'
    elif staged and how == "pill":
        extra = f'<span class="stp">{words}</span>'
    check = "on" if staged == N else "part" if staged else ""
    icons = (ib("columns-2", "Side by side", "n") + ib("chevrons-down-up", "Fold every file", "n") + ib("search", "Find in the changes", "n")
             + ib("maximize-2", "Expand", "n") + ib("ellipsis", "Stash, discard and more", "n"))
    return (f'<div class="tb">{ch.box(check, "Stage All")}<button class="tl" type="button" aria-label="Files">{N} files{pm}{extra}{icon("chevron-down", "xxs")}</button>'
            f'{ch.SPACE}{icons}</div>')


def staged_pane(how: str, staged: int = 2, short: bool = False, lines: bool = True, part: bool = False) -> str:
    """A, written, with the first `staged` files staged, or the first of them
    only partly when `part`."""
    left = f'<span class="stl">{icon("check")}{staged} staged</span>' if how == "row" and staged else ""
    if staged == 0:
        commit = "Commit All" if short else COMMIT_ALL
    else:
        commit = "Commit" if short else f"Commit {staged} File{'s' if staged > 1 else ''}"
    checks = ["part" if part and i == 0 else "on" if i < staged else "" for i in range(N)]
    rows = "".join(ch.block(f, c, is_open=False) for f, c in zip(FILES, checks))
    return box("a", "written", commit=commit, left=left, some=bool(staged), short=short) + files_bar(how, staged, lines) + f'<div class="files">{rows}</div>'


def staged_crop(how: str, name: str, title: str, note: str) -> Board:
    inner = f'<div class="main">{title_row()}<div style="flex:1;min-height:0;display:flex">{graph()}<div class="pane bl">{staged_pane(how)}</div></div></div>'
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{CROP_W}px;height:{CROP_H}px">{inner}</div></div>'
    return plain(f"Mb-Staged-{name}.dc.html", title, body, CROP_W, CROP_H, note)


def row_staged() -> list[Board]:
    return [staged_crop(how, name, title, note) for how, name, title, note in STAGED_WAYS]


def board_staged_states() -> Board:
    """The orange words in every state, in both appearances."""
    states = [
        ("Nothing staged", "Only how many changed. Commit says Stage All and Commit.", lambda: staged_pane("words", 0), ""),
        ("One staged", "", lambda: staged_pane("words", 1), ""),
        ("Two staged", "", lambda: staged_pane("words", 2), ""),
        ("Part of a file staged", "It counts, as it does for Commit. Its check has a dash.", lambda: staged_pane("words", 1, part=True), ""),
        ("Everything staged", "All staged, beside Commit 4 Files.", lambda: staged_pane("words", N), ""),
        ("A narrow pane", "At 400 points the lines go first, and the words stay.", lambda: staged_pane("words", 2, short=True, lines=False), "n400"),
    ]
    cells = ['<div></div><div class="mhd">Light</div><div class="mhd">Dark</div>']
    for label, line, draw, cls in states:
        inner = draw()
        cells.append(f'<div class="mlb"><b>{label}</b><span>{line}</span></div>'
                     f'<div class="cell sg {cls}">{inner}</div>'
                     f'<div class="w dk" style="color:var(--tx)"><div class="cell sg {cls}">{inner}</div></div>')
    w, h = 36 * 2 + 230 + 660 * 2 + 44 * 2, 2140
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{w}px;height:{h}px;display:block"><div class="msheet ag">{"".join(cells)}</div></div></div>'
    return plain("Mb-Staged-States.dc.html", "The staged count in every state", body, w, h,
                 "The words come with the first staged file and go with the last, so the row only grows when there's something for Commit to take. Part of a file counts as staged, as Commit counts it. When everything is staged they say all staged rather than repeating the number before them.")


# ---------------------------------------------------------------- Try it

TRY_H = 640
TRY_ROWS = 21
STORY = [
    {"kind": "work", "words": "Run the feed tests", "ago": "3 min", "ms": 6000},
    {"kind": "work", "words": "Read src/feeds/ingest.ts", "ago": "3 min", "ms": 5000},
    {"kind": "wait", "words": "Approval required: npm run test:feeds", "ago": "4 min", "ms": 7000},
    {"kind": "work", "words": "Fix the retry test that waits too long", "ago": "5 min", "ms": 6000},
    {"kind": "done", "words": "The feed tests pass, and a feed now gives up after five tries", "ago": "now", "ms": 9000},
]


def try_history(live: str | None = None) -> str:
    """History with a hole for each row's class and click, and for the fills
    the dots take from the row they're on."""
    html = wk.history(history_rows(live=live), "w-feed", False, TRY_ROWS)
    count = [0]

    def row(m: re.Match) -> str:
        i = count[0]
        count[0] += 1
        return f'<button class="{{{{c{i}}}}}" type="button" onClick="{{{{p{i}}}}}"'
    html = re.sub(r'<button class="hr(?: sel)?" type="button"', row, html)
    html = html.replace('r="4" style="fill:var(--sel);stroke:', 'r="4" style="fill:{{liveFill}};stroke:', 1)
    html = html.replace('r="6.6" style="fill:var(--bg);stroke:', 'r="6.6" style="fill:{{headFill}};stroke:', 1)
    return html


TRY_JS = r"""
const ROWS = __ROWS__;
const STORY = __STORY__;
const WRITTEN = [
  ['Stop retrying a feed after five failures', 'A feed that kept failing held its slot in the queue for good.'],
  ['Give up on a feed after five failed tries', 'Each try waits twice as long as the last, and a feed that still fails gives its slot back.'],
];
const SHADE = { work: 'shim', wait: 'warn', done: 'mu' };
class Component extends DCLogic {
  constructor(props) {
    super(props);
    this.state = { sel: 'w-feed', focused: false, subject: '', body: '', writing: false, wrote: null, menu: false, agent: 'claude', note: '', turn: 0, step: 0 };
    this.timer = null;
    this.still = typeof matchMedia === 'function' ? matchMedia('(prefers-reduced-motion: reduce)') : null;
    this.onMotion = () => { clearTimeout(this.story); if (!this.isStill()) this.schedule(); };
  }
  isStill() { return !!(this.still && this.still.matches); }
  componentDidMount() {
    if (!STORY) return;
    if (this.still && this.still.addEventListener) this.still.addEventListener('change', this.onMotion);
    if (!this.isStill()) this.schedule();
  }
  componentWillUnmount() {
    clearTimeout(this.timer); clearTimeout(this.blurTimer); clearTimeout(this.story);
    if (this.still && this.still.removeEventListener) this.still.removeEventListener('change', this.onMotion);
  }
  schedule() {
    clearTimeout(this.story);
    this.story = setTimeout(() => { this.setState({ step: (this.state.step + 1) % STORY.length }); this.schedule(); }, STORY[this.state.step].ms);
  }
  advance() {
    if (!STORY) return;
    this.setState({ step: (this.state.step + 1) % STORY.length }, () => { if (!this.isStill()) this.schedule(); });
  }
  focus() { clearTimeout(this.blurTimer); if (!this.state.focused) this.setState({ focused: true, note: '' }); }
  blur() { clearTimeout(this.blurTimer); this.blurTimer = setTimeout(() => this.setState({ focused: false }), 0); }
  describe() {
    if (this.state.writing) { clearTimeout(this.timer); this.setState({ writing: false }); return; }
    const before = { subject: this.state.subject, body: this.state.body };
    const next = WRITTEN[this.state.turn % WRITTEN.length];
    this.setState({ writing: true, menu: false, note: '' });
    this.timer = setTimeout(() => this.setState({ writing: false, subject: next[0], body: next[1], wrote: before, turn: this.state.turn + 1 }), 1600);
  }
  undo() { const b = this.state.wrote; if (b) this.setState({ subject: b.subject, body: b.body, wrote: null }); }
  commit() {
    if (!this.has() || this.state.writing) return;
    this.setState({ subject: '', body: '', wrote: null, menu: false, note: 'Committed, though not really: the files stay so you can try again.' });
  }
  has() { return /\S/.test(this.state.subject + this.state.body); }
  renderVals() {
    const s = this.state, look = STORY ? 'A' : (this.props.look ?? 'A');
    const key = { Today: 't', A: 'a', B: 'b', C: 'c', D: 'd' }[look] || look;
    const has = this.has(), isLive = s.sel === 'w-feed';
    const v = { theme: this.props.dark ? 'dk' : '' };
    ROWS.forEach((r, i) => {
      v['c' + i] = r.id === s.sel ? 'hr sel' : 'hr';
      v['p' + i] = () => this.setState({ sel: r.id, menu: false, note: '', focused: false });
    });
    const row = ROWS.find((r) => r.id === s.sel) || ROWS[1];
    const onKey = (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); this.commit(); } };
    const step = STORY ? STORY[s.step] : { kind: '', words: '', ago: '' };
    return {
      ...v,
      liveFill: isLive ? 'var(--sel)' : 'var(--bg)',
      headFill: s.sel === 'feed2' ? 'var(--sel)' : 'var(--bg)',
      isLive, isCommit: !isLive,
      cSubject: row.subject, cAuthor: row.author, cDate: row.date, cHash: row.hash,
      boxCls: 'mbw o' + key + (s.focused ? ' f' : '') + (s.writing ? ' wr' : '') + (STORY ? ' hastab' : ''),
      keep: (e) => { if (!e.target.closest('input,textarea')) e.preventDefault(); },
      isToday: key === 't', isSplit: key !== 't',
      writing: s.writing, notWriting: !s.writing,
      canUndo: !!s.wrote && !s.writing,
      words: has ? 'Rewrite' : 'Describe All',
      isClaude: s.agent === 'claude', isCodex: s.agent === 'codex',
      dscCls: 'dsc' + (s.menu ? ' open lit' : ''),
      goCls: 'go' + (has && !s.writing ? '' : ' off'),
      subject: s.subject, body: s.body, hint: PLACEHOLDER, count: s.subject.length || '',
      hasNote: !!s.note, noteText: s.note,
      menu: s.menu, pickedClaude: s.agent === 'claude' ? 'ac on' : 'ac', pickedCodex: s.agent === 'codex' ? 'ac on' : 'ac',
      isWork: step.kind === 'work', isWait: step.kind === 'wait', isDone: step.kind === 'done',
      agentWords: step.words, agentAgo: step.ago,
      agentCls: 'fade aw ' + (SHADE[step.kind] || ''), liveCls: 'fade ' + (SHADE[step.kind] || ''),
      advance: () => this.advance(),
      onSubject: (e) => this.setState({ subject: e.target.value, wrote: null }),
      onBody: (e) => this.setState({ body: e.target.value, wrote: null }),
      onFocus: () => this.focus(), onBlur: () => this.blur(), onKey,
      describe: () => this.describe(), undo: () => this.undo(), commit: () => this.commit(),
      toggleMenu: () => this.setState({ menu: !s.menu }), closeMenu: () => this.setState({ menu: false }),
      pickClaude: () => this.setState({ agent: 'claude', menu: false }), pickCodex: () => this.setState({ agent: 'codex', menu: false }),
    };
  }
}
"""


def board_try(story: bool = False) -> Board:
    sc = wk.sc_if
    marks = sc("isWork", wk.mark("work")) + sc("isWait", wk.mark("wait")) + sc("isDone", wk.mark("done"))
    live = None
    if story:
        live = (f'<span class="mu" style="flex:none">{N} changed files</span><span class="vs" style="margin:0 3px"></span>{marks}'
                '<span class="{{liveCls}}" style="flex:1 1 0">{{agentWords}}</span><span class="mu num" style="font-size:12px;width:40px;text-align:right;flex:none">{{agentAgo}}</span>')
    rows = [{"id": r.id, "subject": r.subject, "author": r.author, "date": r.date, "hash": r.hash} for r in history_rows()[:TRY_ROWS]]
    logo = sc("isClaude", icon("claude", "s")) + sc("isCodex", icon("codex", "s"))
    today_d = (f'<span class="dsc0"><button class="dw" type="button" onClick="{{{{describe}}}}">{{{{words}}}}</button>'
               f'<button class="dmk" type="button" aria-label="Choose the agent" onClick="{{{{toggleMenu}}}}">{logo}</button></span>')
    split_d = (f'<span class="{{{{dscCls}}}}"><button class="dw" type="button" onClick="{{{{describe}}}}">{logo}{{{{words}}}}</button>'
               f'<button class="cv" type="button" aria-label="Choose the agent" onClick="{{{{toggleMenu}}}}">{icon("chevron-down", "xxs")}</button></span>')
    fields = ('<div style="display:flex;gap:10px"><input class="f1" aria-label="Commit message, first line" placeholder="{{hint}}" value="{{subject}}" '
              'onChange="{{onSubject}}" onFocus="{{onFocus}}" onBlur="{{onBlur}}" onKeyDown="{{onKey}}"><span class="num mu" style="font-size:11px">{{count}}</span></div>'
              '<textarea class="f2" aria-label="Commit message, the rest" value="{{body}}" onChange="{{onBody}}" onFocus="{{onFocus}}" onBlur="{{onBlur}}" onKeyDown="{{onKey}}"></textarea>')
    bars = '<div class="bars"><i style="width:70%"></i><i style="width:92%"></i><i style="width:56%"></i></div>'
    shut = '<div class="shut" onClick="{{closeMenu}}"></div>'
    popover = (f'<div class="apop" style="right:181px"><div class="aph">Default agent</div><div class="acs">'
               f'<button class="{{{{pickedClaude}}}}" type="button" onClick="{{{{pickClaude}}}}">{icon("claude", "s")}<span class="nm"><b>Claude Code</b><span>claude</span></span></button>'
               f'<button class="{{{{pickedCodex}}}}" type="button" onClick="{{{{pickCodex}}}}">{icon("codex", "s")}<span class="nm"><b>Codex</b><span>codex</span></span></button></div>'
               '<div class="an">Selection saved automatically. Resolve and Fix use the same agent.</div></div>')
    tools = (f'<div class="tools mrow">{ch.MODE}{ch.SHIELD}<span class="sp"></span>'
             + sc("canUndo", f'<button class="tl" type="button" onClick="{{{{undo}}}}">{icon("undo-2", "s")}Undo</button>')
             + sc("writing", f'<button class="tl on" type="button" onClick="{{{{describe}}}}">{logo}Stop</button>')
             + sc("notWriting", sc("isToday", today_d) + sc("isSplit", split_d))
             + f'<span class="{{{{goCls}}}}"><button type="button" onClick="{{{{commit}}}}">{COMMIT_ALL}</button><button class="cv" type="button" aria-label="More ways to commit">{icon("chevron-down", "xxs")}</button></span></div>')
    tab = ""
    if story:
        tab = ('<button class="atab" type="button" onClick="{{advance}}" aria-label="What the agent is doing"><span class="ag2">' + marks
               + '<span class="{{agentCls}}">{{agentWords}}</span><span class="ago">{{agentAgo}}</span>' + sc("isWait", icon("chevron-down", "xxs")) + "</span></button>")
    message = ('<div class="{{boxCls}}">' + tab + '<div class="mb" onMouseDown="{{keep}}">' + sc("hasNote", '<div class="mnote">{{noteText}}</div>')
               + '<div class="txt mtx">' + sc("writing", bars) + sc("notWriting", fields) + "</div>" + tools + sc("menu", popover) + "</div></div>")
    pane_live = sc("menu", shut) + message + ch.toolbar(FILES, "") + f'<div class="files">{files()}</div>'
    commit = ('<div class="chead"><div class="ti">{{cSubject}}</div><div class="me"><span>{{cAuthor}}</span><span>·</span><span>{{cDate}}</span><span>·</span>'
              '<span class="mono" style="font-size:11.5px">{{cHash}}</span></div></div>' + ch.toolbar(COMMITTED, None) + f'<div class="files">{files(COMMITTED, None)}</div>')
    graph_html = f'<div class="mid" style="flex:none;width:{GRAPH}px"><div class="hist grow">{try_history(live)}</div></div>'
    inner = (f'<div class="main">{title_row()}<div style="flex:1;min-height:0;display:flex">{graph_html}<div class="pane bl">'
             + sc("isLive", pane_live) + sc("isCommit", commit) + "</div></div></div>")
    body = f'<div class="w {{{{theme}}}}"><div class="win" style="width:{CROP_W}px;height:{TRY_H}px">{inner}</div></div>'
    script = (TRY_JS.replace("__ROWS__", json.dumps(rows)).replace("__STORY__", json.dumps(STORY) if story else "null")
              .replace("PLACEHOLDER", json.dumps(PLACEHOLDER)))
    if story:
        return plain("Mb-Agent-Try.dc.html", "Try it with an agent", body, CROP_W, TRY_H,
                     "A with the tab, live. The agent goes through a short story by itself, the same words in the tab and in history's row, and a click on the tab moves it on. With Reduce Motion on, only the click does. The message box works as in the first Try it.",
                     script=script)
    props = {"look": {"editor": "enum", "options": ["Today", "A", "B", "C", "D"], "default": "A"}}
    return plain("Mb-Try.dc.html", "Try it", body, CROP_W, TRY_H,
                 "A, live. Describe writes a made-up message after a moment, with the agent's orange line round the box while it does, Undo puts back what was there, and the chevron picks Claude Code or Codex. Commit clears the box and leaves the files, since nothing's really committed, and ⌘↩ does the same. Tweaks switches the look to Today, B, C or D.",
                 script=script, props=props)


# ---------------------------------------------------------------- the page


def all_boards() -> list[list[Board]]:
    return [
        [board_today()],
        row_of("rest"),
        row_of("focus"),
        row_of("written"),
        [board_describe(False), board_describe(True)],
        [board_full(False), board_full(True)],
        [board_try()],
        row_agent(),
        [board_tab_states()],
        [board_try(story=True)],
        tint_row(),
        row_staged(),
        [board_staged_states()],
    ]


TITLES = [
    "A message box that asks for words",
    "Right after you pick the uncommitted row",
    "With the cursor in the box",
    "Written, with the cursor back in the files",
    "Describe as a split button",
    "A in the whole window",
    "Try it",
    "An agent at work, around A",
    "The tab in every state",
    "Try it with an agent",
    "A, filled with D's tint",
    "How many are staged",
    "The staged count in every state",
]

INTROS = [
    "Picking the uncommitted row in history puts the message at the top of the pane, where decision 189 has it. The box has the same white as the files under it and only a line between them, so nothing says you can type there, and clicking into it changes nothing but the cursor. These boards keep it where it is and change how it's drawn, at rest and while you type. A to D also draw Describe the way you asked: the agent's icon, the words, a thin line and a chevron, shaped like Commit.",
    "Each option the moment the pane opens. Only the box changes: the title row, the graph and the files are the same on every board.",
    "The same boxes once you click into them, before you type. Today nothing changes here but the cursor.",
    "With words in the box and the cursor elsewhere, the box still has to read as a box, and Commit has to stay the one orange thing.",
    "Describe gets Commit's shape: the default agent's icon and the words run the agent, and the chevron past the line opens the picker, as Commit's opens more ways to commit. At rest it has a gray edge, so it reads as a button without a second fill, and the agent's orange line from decision 68 runs round it under the pointer.",
    "A while you type, light and dark.",
    "Press Play. Click the uncommitted row or a commit, click into the message and type, and try Describe and its chevron.",
    "While an agent works in the worktree, the files under the box are changing, so the box can say so. Since decision 189 a wide window says what a working agent is doing only in its row in history and in the sidebar, and the strip over the pane speaks only for one that waits. Each board is A with the uncommitted row selected and Claude Code running the feed tests, which history's row already says.",
    "The tab in each state, light and dark.",
    "Press Play. The agent works, asks for approval, works again and finishes, and the tab and history's row follow it.",
    "You liked D's color too. Here it fills A's rounded box rather than the band, so the buttons keep their room inside the edge.",
    "You asked to show how many files are staged, near the count of what changed, maybe in the brand's orange to tie it to Commit. Each board is A with a message written and two of the four files staged.",
    "The orange words, light and dark, from nothing staged to everything.",
]

EXTRA_NOTES = {
    "nMbPick": {
        "x": 1080, "row": 0, "w": 900,
        "text": "I'd build A, with Describe as a split button. A border is how a Mac says “type here”. It costs 22 points of height, and its ring in Commit's orange says the box is listening without adding color anywhere at rest. B's shadow says the box floats, which only popovers do in Roga. C's gray is already the gray of a disabled button. D's tint reads like a warning and competes with Commit.",
    },
    "nMbOpen": {
        "x": 2060, "row": 0, "w": 900,
        "text": "Still open. Should a click on the uncommitted row put the cursor in an empty message, so you land in the lit box straight away? A click could, but moving through history with the arrow keys shouldn't, or the next arrow would move in the message instead. And A's border moves the text about 10 points further in than the files' row under it.",
    },
    "nMbAgentPick": {
        "x": 1080, "row": 7, "w": 900,
        "text": "Dropped on December 18, 2026 (decision 197). The tab looked right, but history's selected row says the same thing just to the left of it at the same height, so every place drawn here only repeated that row. These boards stay as the record of why.",
    },
    "nMbStagedPick": {
        "x": 1080, "row": 11, "w": 900,
        "text": "Built on December 18, 2026 (decision 197): the words in the files' row, in orange, after the thin line history's row has between its words. That's where you tick the checks, so the number changes where you're looking, and the orange is already the checks' and Commit's. The pill says the same thing louder, as a badge, and the box's row already has Commit 2 Files.",
    },
    "nMbAgentOpen": {
        "x": 2060, "row": 7, "w": 900,
        "text": "Built from this page: A, plain, with the ring only while the cursor is in the box, and Describe with the agent's icon in front and a chevron after the line, which Resolve, Fix and Try Again now share.",
    },
}


def page_bottom(data: dict) -> int:
    """Where what's already on the page ends, so the new rows go under it."""
    low = 0
    for k, v in data["boards"].items():
        if v.get("page") == PAGE_ID and not OWN.match(k):
            low = max(low, v["y"] + v["h"])
    for k, v in data["notes"].items():
        if v.get("page") == PAGE_ID and not OWN.match(k):
            low = max(low, v["y"] + 400)
    return low


@click.command()
@click.option("--out", "out", type=click.Path(file_okay=False, path_type=Path), required=True, help="The folder that holds project/.")
@click.option("--canvas", "canvas", type=click.Path(dir_okay=False, exists=True, path_type=Path), help="A canvas.json to add the boards to.")
def main(out: Path, canvas: Path | None) -> None:
    """Write the message box boards, and optionally merge them into a canvas.json."""
    rows = all_boards()
    project = out / "project"
    project.mkdir(parents=True, exist_ok=True)
    for b in (b for r in rows for b in r):
        (project / b.file).write_text(b.html)
        click.echo(f"{b.file}  {b.w}×{b.h}  {len(b.html) // 1024} KB")
    if not canvas:
        return
    data = json.loads(canvas.read_text())
    boards: dict[str, dict] = {}
    notes: dict[str, dict] = {}
    tops: list[int] = []
    y = (page_bottom(data) + 900 + 99) // 100 * 100
    for index, row in enumerate(rows):
        tops.append(y)
        width = sum(b.w for b in row) + 80 * (len(row) - 1)
        notes[f"tMb{index}"] = {"x": 0, "y": y - 520, "text": TITLES[index], "kind": "title1", "maxW": max(width, 2000), "page": PAGE_ID}
        notes[f"nMb{index}"] = {"x": 0, "y": y - 340, "w": 1000, "text": INTROS[index], "page": PAGE_ID}
        x = 0
        for b in row:
            boards[b.file] = {"x": x, "y": y, "w": b.w, "h": b.h, "page": PAGE_ID, "title": b.title, **({"is_interactive": True} if b.interactive else {})}
            notes["nMb" + re.sub(r"[^A-Za-z0-9]", "", b.file.removesuffix(".dc.html").removeprefix("Mb-"))] = {
                "x": x, "y": y + b.h + 40, "w": min(b.w, 720), "text": b.note, "page": PAGE_ID}
            x += b.w + 80
        y += max(b.h for b in row) + 40 + 300 + 640
    for key, note in EXTRA_NOTES.items():
        notes[key] = {"x": note["x"], "y": tops[note["row"]] - 340, "w": note["w"], "text": note["text"], "page": PAGE_ID}

    clashes = sorted(k for k in list(notes) + list(boards) if (k in data["notes"] or k in data["boards"]) and not OWN.match(k))
    if clashes:
        raise click.ClickException(f"Already used: {', '.join(clashes)}")
    stale = sorted(k for k in data["boards"] if OWN.match(k) and k not in boards)
    data["boards"] = {k: v for k, v in data["boards"].items() if not OWN.match(k)} | boards
    data["notes"] = {k: v for k, v in data["notes"].items() if not OWN.match(k)} | notes
    data["order"] = [f for f in data["order"] if f in data["boards"]] + [f for f in boards if f not in data["order"]]
    canvas.write_text(json.dumps(data, ensure_ascii=False, indent=2))
    click.echo(f"Merged {len(boards)} boards and {len(notes)} notes into {canvas}, from y {tops[0]}")
    for name in stale:
        click.echo(f"No longer drawn, remove from the canvas: project/{name}")


if __name__ == "__main__":
    main()
