# /// script
# requires-python = ">=3.11"
# dependencies = ["click>=8.1"]
# ///
"""Draws four ways to resolve conflicts, beside today's, for Roga's design canvas.

Decision 60 put a band with four buttons over each conflict, and decision 189
moved it into one scroll of files. These boards keep it in that pane and change
how someone answers: check the version to keep (A), switch versions in place
(B), one conflict at a time (C), or review an agent's answers (D).

    uv run docs/design/conflicts/boards.py --out /path/to/root --canvas /path/to/root/project/canvas.json

The canvas has as many pages as it can hold, so the boards go on the Resolving
conflicts page, under its own rows. Only `Cn-` boards and `tCn`/`nCn` notes are
replaced. Every board is the same clickable prototype, opened at another moment.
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


mb = _load("message_box_boards", HERE.parent / "message-box" / "boards.py")
ch, wk, td = mb.ch, mb.wk, mb.td
esc, icon, ib, Board = wk.esc, wk.icon, wk.ib, wk.Board
sc, each = wk.sc_if, wk.sc_for

PAGE_ID = "conflicts"
OWN = re.compile(r"^(Cn-|tCn|nCn)")
GRAPH = ch.GRAPH
W, H = wk.W - wk.SIDE, 900
OPTIONS = {
    "Today": "Today",
    "A": "A · Check what you keep",
    "B": "B · Switch in place",
    "C": "C · One at a time",
    "D": "D · Start from an answer",
}


# ---------------------------------------------------------------- the merge

OURS = {"name": "feed-retries", "poss": "feed-retries's", "hash": "80027bbe", "subject": "Retry failed feeds with exponential backoff", "who": "Noor Haddad", "when": "Nov 29 at 11:54 AM"}
THEIRS = {"name": "main", "poss": "main's", "hash": "5be2c7d1", "subject": "Give up on a feed that takes too long", "who": "Theo Castellano", "when": "Nov 29 at 3:10 PM"}


def code(text: str) -> list[str]:
    return text.strip("\n").split("\n")


CONFLICTS = {
    "c1": {
        "file": "ingest", "line": 3, "below": code('import { fetchFeed } from "./fetch";\nimport { schedule } from "./schedule";\nimport { Feed } from "./types";\n\n/** Feeds whose next poll has come, the longest overdue first. */'),
        "base": [],
        "ours": code('import { backoff } from "./backoff";'),
        "theirs": code('import { FeedTimeout } from "./errors";'),
        "before": code('import { log } from "../log";\nimport { store } from "../store";'),
        "after": code('import { fetchFeed } from "./fetch";\nimport { schedule } from "./schedule";'),
        "claude": [("ours", 'import { backoff } from "./backoff";'), ("theirs", 'import { FeedTimeout } from "./errors";')],
        "why": "Each side added an import, and ingest.ts uses both.",
    },
    "c2": {
        "file": "ingest", "line": 21,
        "base": code("      const report = await fetchFeed(feed);"),
        "ours": code("      const report = await backoff(() => fetchFeed(feed), { tries: 5 });\n      feed.failures = 0;"),
        "theirs": code("      const report = await fetchFeed(feed, { timeout: 30_000 });"),
        "before": code("  for (const feed of due(feeds)) {\n    try {"),
        "after": code('      await store.write(feed.id, report);\n    } catch (error) {\n      log.warn("feed failed", { id: feed.id, error });\n    }'),
        "claude": [("ours", "      const report = await backoff("), ("theirs", "        () => fetchFeed(feed, { timeout: 30_000 }),"), ("ours", "        { tries: 5 },"),
                   ("ours", "      );"), ("ours", "      feed.failures = 0;")],
        "above": code("/** Reads every feed whose next poll has come. */\nexport async function pollFeeds(feeds: Feed[]) {\n  for (const feed of due(feeds)) {\n    try {"),
        "below": code('      await store.write(feed.id, report);\n    } catch (error) {\n      log.warn("feed failed", { id: feed.id, error });\n    }\n    schedule(feed);\n  }\n}'),
        "why": "Keeps the five tries and gives each one main's 30 seconds.",
    },
    "c3": {
        "file": "limits", "line": 4,
        "base": code("export const MAX_IN_FLIGHT = 8;"),
        "ours": code("export const MAX_IN_FLIGHT = 4;"),
        "theirs": code("export const MAX_IN_FLIGHT = 12;"),
        "before": code('import { MINUTE } from "../core";\n\n/** How many feeds to read at once. */'),
        "after": code("\n/** How long a feed rests between polls. */\nexport const REST = 15 * MINUTE;"),
        "claude": None,
        "why": "One side lowered 8 to 4 and the other raised it to 12. Neither commit says why.",
    },
}
PARTS = {
    "ingest": [("code", CONFLICTS["c1"]["before"]), ("conflict", "c1"), ("code", CONFLICTS["c1"]["after"]),
               ("gap", 13, "export async function pollFeeds(feeds: Feed[]) {"),
               ("code", CONFLICTS["c2"]["before"]), ("conflict", "c2"), ("code", CONFLICTS["c2"]["after"])],
    "limits": [("code", CONFLICTS["c3"]["before"]), ("conflict", "c3"), ("code", CONFLICTS["c3"]["after"])],
}


def marked(base: list[str], side: list[str]) -> list[list]:
    """A side's lines as runs of text, with the words that differ from what
    both sides started from marked."""
    out = []
    for i, line in enumerate(side):
        spans = td._words(base[i], line)[1] if i < len(base) else []
        runs, at = [], 0
        for s, e in spans:
            if s > at:
                runs.append([line[at:s], 0])
            runs.append([line[s:e], 1])
            at = e
        if at < len(line) or not runs:
            runs.append([line[at:] or " ", 0])
        out.append(runs)
    return out


def data() -> dict:
    conflicts = {}
    for key, c in CONFLICTS.items():
        conflicts[key] = {
            "id": key, "file": c["file"], "line": c["line"], "why": c["why"],
            "ours": marked(c["base"], c["ours"]), "theirs": marked(c["base"], c["theirs"]),
            "claude": [{"from": f, "s": [[t, 0]]} for f, t in c["claude"]] if c["claude"] else None,
            "before": c.get("above", c["before"]), "after": c.get("below", c["after"]),
        }
    files = [{"key": "ingest", "name": "ingest.ts", "dir": "src/feeds"}, {"key": "limits", "name": "limits.ts", "dir": "src/feeds"}]
    return {
        "ours": OURS, "theirs": THEIRS, "conflicts": conflicts,
        "files": [{**f, "parts": [list(p) for p in PARTS[f["key"]]]} for f in files],
    }


# ---------------------------------------------------------------- styles

CSS = r"""
.w{--ours:#2559b0;--theirs:#7136b8;--oursb:rgba(0,122,255,.08);--theirsb:rgba(175,82,222,.08);--oursw:rgba(0,122,255,.2);--theirsw:rgba(175,82,222,.2);--band:#f4f4f2;--pale:rgba(201,68,2,.14);--desk:#f7f7f6;--otag:#ebf4ff;--ttag:#f9f1fc}
.w.dk{--ours:#8fb4f7;--theirs:#c4a2ff;--oursb:rgba(10,132,255,.13);--theirsb:rgba(191,90,242,.13);--oursw:rgba(10,132,255,.36);--theirsw:rgba(191,90,242,.36);--band:#2a2a29;--pale:rgba(240,129,63,.24);--desk:#1d1d1d;--otag:#1f2f42;--ttag:#36293f}
.w .o{color:var(--ours)}.w .t{color:var(--theirs)}
.wrap{display:flex;flex-direction:column;outline:0}
.dev{height:44px;flex:none;display:flex;align-items:center;gap:6px;padding:0 10px;background:#1f1f1e;color:#cfcfca;border-radius:12px 12px 0 0;font-size:12.5px;white-space:nowrap}
.w .dev button{height:28px;padding:0 11px;border-radius:8px;color:#cfcfca}
.w .dev button:hover{background:rgba(255,255,255,.1)}
.w .dev button.on{background:#f3f3f1;color:#1a1a1a;font-weight:500}
.dev .vs{background:#4a4a48}
.dev+.win{border-radius:0 0 12px 12px}
.scr{flex:1;min-height:0;overflow-y:auto;overflow-x:hidden;position:relative;overflow-anchor:none;background:var(--bg)}
.scr .fhd{position:sticky;top:0;z-index:4;border-top:1px solid var(--line);margin-top:-1px}
.w .fhd .hot{font-size:12px;color:var(--del);flex:none;padding:0 4px}
.w .fhd .hot.ok{color:var(--tx2)}
.w .dsc.sm{height:24px;border-radius:7px;font-size:12px}
.w .bx.off:hover{border-color:var(--act);background:var(--pale)}
.w .btn{height:24px;display:inline-flex;align-items:center;gap:5px;padding:0 9px;border-radius:7px;font-size:12px;font-weight:500;flex:none;white-space:nowrap;box-shadow:inset 0 0 0 1px var(--dedge);background:var(--bg)}
.w .btn:hover{background:var(--card)}
.w .btn.go1{background:var(--fill);color:#fff;box-shadow:none}
.w .btn.go1:hover{filter:brightness(1.08)}
.w .btn.ghost{box-shadow:none;background:none;color:var(--tx2);font-weight:400}
.w .btn.ghost:hover{background:var(--hov);color:var(--tx)}
.w .btn.ag1:hover{box-shadow:inset 0 0 0 1px var(--act)}
.w .btn svg.i{width:12px;height:12px;stroke-width:2.2}
.w .left{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 4px 0 2px;color:var(--del);font-weight:500;font-size:12.5px}
.w .left.ok{color:var(--tx2)}
.w .left.ok svg.i{color:var(--add)}
.cbl{font:12px/19px ui-monospace,"SF Mono",Menlo,monospace}
.cl{display:grid;grid-template-columns:4px 40px minmax(0,1fr);height:19px;white-space:pre}
.cl>span{color:var(--tx3);text-align:right;padding-right:8px;font-size:11px}
.cl i{display:block}
.cl code{font:inherit;overflow:hidden;padding-left:7px}
.cl.o{background:var(--oursb);color:inherit}.cl.o i{background:var(--ours)}
.cl.t{background:var(--theirsb);color:inherit}.cl.t i{background:var(--theirs)}
.w .cl.o,.w .cl.t{color:var(--tx)}
.cl.ko i{background:var(--ours)}.cl.kt i{background:var(--theirs)}.cl.kc i{background:var(--act)}
.cl.o .cw{background:var(--oursw)}.cl.t .cw{background:var(--theirsw)}
.cl.ko .cw,.cl.kt .cw,.now .cw.cw{background:none}
.w .gap.st{cursor:default}

/* today */
.bnd{height:38px;display:flex;align-items:center;gap:6px;padding:0 6px 0 10px;background:var(--band);border-top:1px solid var(--line);border-bottom:1px solid var(--line);white-space:nowrap;position:relative}
.bnd .bl{display:flex;align-items:center;gap:7px;font-size:12.5px;font-weight:600;color:var(--del)}
.bnd .bl svg.i{width:12px;height:12px;stroke-width:2.2}
.bnd .bl.ok{color:var(--tx2);font-weight:400}.bnd .bl.ok svg.i{color:var(--add)}
.w .bb{height:22px;padding:0 8px;border-radius:6px;border:1px solid var(--line);background:var(--bg);font-size:12px;font-weight:500}
.w .bb:hover{background:var(--card)}
.w .bb.o{border-color:var(--ours)}.w .bb.t{border-color:var(--theirs)}
.w .bb.link{border-color:transparent;background:none;color:var(--act)}
.sdl{height:19px;display:flex;align-items:center;gap:8px;padding-left:10px;font-size:12px;white-space:nowrap;position:relative}
.sdl::before{content:"";position:absolute;left:0;top:0;bottom:0;width:4px}
.sdl.o{background:var(--oursb)}.sdl.o::before{background:var(--ours)}
.sdl.t{background:var(--theirsb)}.sdl.t::before{background:var(--theirs)}
.sdl b{font-weight:600}.sdl span{color:var(--tx2)}
.edp{position:absolute;right:8px;top:34px;width:560px;z-index:9;background:var(--bg);border:1px solid var(--dedge);border-radius:12px;box-shadow:var(--psh);padding:14px;white-space:normal;display:flex;flex-direction:column;gap:8px}
.edp textarea{border:1px solid var(--edge)}
.row{display:flex;align-items:center;gap:6px}

.w textarea.ed{display:block;width:100%;border:0;outline:0;resize:none;background:none;color:inherit;font:12px/19px ui-monospace,"SF Mono",Menlo,monospace;padding:4px 10px 6px 51px;margin:0;white-space:pre;overflow:auto;caret-color:var(--act)}

.w .ca textarea.ed{padding-left:42px}

/* A: a card with its versions, each with a check */
.ca{position:relative;margin:7px 8px;border:1px solid var(--dedge);border-radius:11px;background:var(--bg);overflow:hidden;transition:border-color .15s ease-out,box-shadow .15s ease-out}
.ca.cur{border-color:var(--ring);box-shadow:0 0 0 3px var(--halo)}
.ca.work{border-color:var(--act);box-shadow:none;animation:cnbeat 1.4s ease-in-out infinite alternate}
@keyframes cnbeat{from{border-color:var(--act)}to{border-color:var(--ring)}}
.w .ver{display:block;width:100%;position:relative;border-bottom:1px solid var(--line)}
.ver .vh{display:flex;align-items:center;gap:8px;height:32px;padding:0 12px 0 12px;font-size:12.5px;white-space:nowrap}
.ver .vh b{font-weight:600}
.ver .vh .mu{font-size:12px}
.ver .cl,.ca .cl{grid-template-columns:4px 31px minmax(0,1fr)}
.ver .vb{padding-bottom:6px;display:block}
.w .ver.o{background:var(--oursb)}.w .ver.t{background:var(--theirsb)}
.w .ver.o,.w .ver.t{color:var(--tx)}
.ver .cl.o,.ver .cl.t{background:none}
.ver .cl i{background:none!important}
.w .ver.c .vh b{color:var(--act)}
.w .ver:hover .bx:not(.on){border-color:var(--act);background:var(--pale)}
.w .ver.on{background:var(--bg)}
.w .ver.on .vh b{color:var(--tx)}
.w .ver.shut{background:var(--desk)}
.w .ver.shut .vh{height:28px}
.w .ver.shut .vh b{font-weight:500}
.cft{display:flex;align-items:center;gap:6px;height:36px;padding:0 7px 0 12px;font-size:12px;color:var(--tx2);white-space:nowrap}
.cft svg.i{flex:none}

/* B: one slot and a switch over it */
.cb{border-top:1px solid var(--line);border-bottom:1px solid var(--line)}
.cb.cur .cbh::before,.cd.cur .cdh::before{content:"";position:absolute;left:0;top:0;bottom:0;width:3px;background:var(--act)}
.cbh{position:relative;display:flex;align-items:center;gap:8px;height:40px;padding:0 8px 0 11px;background:var(--band);border-bottom:1px solid var(--line);white-space:nowrap;font-size:12px}
.w .seg.x{background:var(--rsel)}
.w .seg.x button{display:flex;align-items:center;gap:6px;height:24px;padding:0 10px}
.w .seg.x button:hover:not(.on){background:var(--hov)}
.w .seg.x .pt{width:7px;height:7px;border-radius:50%;flex:none}
.pt.o{background:var(--ours)}.pt.t{background:var(--theirs)}
.cbb{position:relative;transition:opacity .1s}
.cbb.peek{background:var(--pale)}
.cbb .tag{position:absolute;right:8px;font:11px/19px -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;font-weight:500;z-index:1;padding-left:10px}
.cbb .tag.o{background:linear-gradient(90deg,transparent,var(--otag) 10px)}.cbb .tag.t{background:linear-gradient(90deg,transparent,var(--ttag) 10px)}

/* C: one conflict over the whole pane */
.cc{flex:1;min-width:0;min-height:0;display:flex;flex-direction:column;background:var(--desk)}
.cct{height:48px;flex:none;display:flex;align-items:center;gap:12px;padding:0 12px 0 18px;border-bottom:1px solid var(--line);background:var(--bg);white-space:nowrap}
.stp{display:flex;gap:5px}
.w .stp button{width:44px;height:20px;display:flex;align-items:center}
.stp i{display:block;width:100%;height:4px;border-radius:2px;background:var(--rsel)}
.stp .was i{background:var(--act)}.stp .now i{background:var(--act);opacity:.45}.stp .was.now i{opacity:1;box-shadow:0 0 0 3px var(--halo)}
.ccb{flex:1;min-height:0;overflow:auto;padding:26px 28px 20px;display:flex;flex-direction:column;gap:16px}
.ccq{display:flex;align-items:baseline;gap:10px;white-space:nowrap}
.ccq h2{margin:0;font-size:17px;font-weight:600;line-height:22px}
.ccg{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:14px}
.w .cv1{display:flex;flex-direction:column;border:1px solid var(--dedge);border-radius:12px;background:var(--bg);overflow:hidden;transition:border-color .15s ease-out,box-shadow .15s ease-out}
.w .cv1:hover{border-color:var(--ring)}
.w .cv1:hover .bx:not(.on){border-color:var(--act);background:var(--pale)}
.w .cv1.on{border-color:var(--act);box-shadow:0 0 0 3px var(--halo)}
.cv1 .h{display:flex;align-items:center;gap:9px;height:38px;padding:0 10px 0 13px;white-space:nowrap}
.cv1 .h b{font-weight:600}
.cv1 .d{padding:0 13px 10px;color:var(--tx2);font-size:12.5px;white-space:nowrap}
.cv1 .k{border-top:1px solid var(--line);padding:9px 0 10px;flex:1;width:100%}
.cv1 .cl,.res .cl{grid-template-columns:4px 6px minmax(0,1fr)}
.cv1 .cl.x{color:var(--tx3)}
.key{display:inline-grid;place-items:center;min-width:18px;height:18px;padding:0 5px;border-radius:5px;background:var(--rsel);font-size:11px;font-weight:500;color:var(--tx2);font-variant-numeric:tabular-nums}
.res{border:1px solid var(--dedge);border-radius:12px;background:var(--bg);overflow:hidden}
.res .h{display:flex;align-items:center;gap:8px;height:36px;padding:0 8px 0 14px;border-bottom:1px solid var(--line);font-weight:600;white-space:nowrap}
.res .h .mu{font-weight:400;font-size:12.5px}
.res .k{padding:9px 0 11px;min-height:58px}
.res .hint{padding:8px 14px;color:var(--tx2);font:13px/20px -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif}
.res textarea.ed{padding:9px 14px 11px 17px}
.ccf{height:56px;flex:none;display:flex;align-items:center;gap:8px;padding:0 18px;border-top:1px solid var(--line);background:var(--bg)}
.w .ccf .btn{height:32px;padding:0 13px;border-radius:9px;font-size:13px;gap:8px}
.w .ccf .btn.go1 .key{background:rgba(255,255,255,.22);color:#fff}
.w .ccf .btn.dim{background:var(--card);color:var(--tx2);box-shadow:none}
.w .sumr{display:flex;align-items:center;gap:10px;width:100%;height:46px;padding:0 14px;border-bottom:1px solid var(--line);white-space:nowrap}
.w .sumr:hover{background:var(--desk)}
.sumr:last-child{border-bottom:0}

/* D: answers to review */
.dst{display:flex;align-items:center;gap:9px;min-height:44px;flex:none;padding:0 9px 0 13px;border-bottom:1px solid var(--line);background:var(--tint);white-space:nowrap}
.dst .big{display:flex;flex-direction:column;gap:2px;padding:11px 0;white-space:normal}
.cd{position:relative;border-top:1px solid var(--line);border-bottom:1px solid var(--line)}
.cdh{position:relative;display:flex;align-items:center;gap:8px;min-height:40px;padding:0 8px 0 12px;background:var(--band);border-bottom:1px solid var(--line);font-size:12.5px;white-space:nowrap}
.cdh.q{background:var(--warnb)}
.cdh svg.i{flex:none}
.cdh svg.i.k1{color:var(--add)}
.cdh .say{min-width:0;overflow:hidden;text-overflow:ellipsis}
.cd .ver:last-child{border-bottom:0}
.leg{display:flex;align-items:center;gap:12px;height:26px;padding:0 12px;font-size:11.5px;color:var(--tx2);border-top:1px solid var(--line)}
.leg i{display:inline-block;width:4px;height:11px;border-radius:1px;margin-right:6px;vertical-align:-1px}
.blank{display:flex;flex-direction:column;gap:10px;align-items:center;justify-content:center;flex:1;color:var(--tx2);padding:40px;text-align:center}
.blank svg.i{color:var(--add);width:26px;height:26px}
.w button:focus-visible,.wrap:focus-visible{outline:2px solid var(--blue);outline-offset:-2px}
@media (prefers-reduced-motion:reduce){.ca,.ca.work,.cv1,.cbb{transition:none;animation:none}}

.csheet{padding:36px 40px 44px;background:var(--bg);display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:30px 44px;align-items:start}
.csheet .lb1{font-weight:600;margin:0 0 3px 8px}
.csheet .ds1{color:var(--tx2);font-size:12.5px;line-height:17px;margin:0 0 6px 8px;min-height:34px}
"""


# ---------------------------------------------------------------- the prototype

JS = r"""
const D = __DATA__;
const OPTION = __OPTION__, MOMENT = __MOMENT__, TRY = __TRY__;
const IDS = Object.keys(D.conflicts);
const SIDE = { ours: 'o', theirs: 't' };
const isSide = (k) => k === 'ours' || k === 'theirs';
const text = (runs) => runs.map((r) => r[0]).join('');

const begin = (opt, moment) => {
  const s = { ans: {}, cur: 'c1', editing: null, draft: '', work: {}, got: {}, peek: null, open: {}, step: 0, plan: 'ask', away: false, marked: {}, mine: {}, done: false };
  if (moment !== 'half') return s;
  if (opt === 'Today') return { ...s, ans: { c1: { kind: 'both' } } };
  if (opt === 'A') return { ...s, ans: { c1: { kind: 'both' } }, cur: 'c2', got: { c2: true } };
  if (opt === 'B') return { ...s, ans: { c1: { kind: 'both' } }, cur: 'c2', peek: { id: 'c2', kind: 'ours' } };
  if (opt === 'C') return { ...s, ans: { c1: { kind: 'both' }, c2: { kind: 'claude' } }, got: { c2: true }, cur: 'c2', step: 1 };
  return { ...s, plan: 'review', got: { c1: true, c2: true, c3: true }, cur: 'c1' };
};

class Component extends DCLogic {
  constructor(props) {
    super(props);
    this.state = { opt: OPTION, theme: null, ...begin(OPTION, MOMENT) };
    this.timers = [];
  }
  componentDidMount() { if (MOMENT === 'half' && OPTION === 'D' && this.scroller) this.scroller.scrollTop = 220; }
  componentWillUnmount() { this.timers.forEach(clearTimeout); }
  setScroller = (el) => { this.scroller = el; };
  restart(opt) { this.timers.forEach(clearTimeout); this.setState({ opt, ...begin(opt, 'start') }); if (this.scroller) this.scroller.scrollTop = 0; }

  // What was clicked stays under the pointer when a version above it folds.
  hold(e, change) {
    const el = e && e.currentTarget, box = this.scroller;
    const top = el && el.getBoundingClientRect ? el.getBoundingClientRect().top : null;
    this.setState(change, () => { if (box && top !== null && el.isConnected) box.scrollTop += el.getBoundingClientRect().top - top; });
  }
  answer(id, ans, e, more) { this.hold(e, (s) => ({ ans: { ...s.ans, [id]: ans }, cur: id, peek: null, editing: null, ...(more || {}) })); }
  // A check goes on and off, and the two sides can both be on.
  check(id, kind, e) {
    const a = this.state.ans[id];
    if (!isSide(kind)) { this.answer(id, a && a.kind === kind ? null : { kind }, e); return; }
    const other = kind === 'ours' ? 'theirs' : 'ours', on = a ? (a.kind === 'both' ? ['ours', 'theirs'] : isSide(a.kind) ? [a.kind] : []) : [];
    const next = on.includes(kind) ? on.filter((k) => k !== kind) : [...on, kind];
    this.answer(id, next.length === 2 ? { kind: 'both' } : next.length ? { kind: next[0] } : null, e);
    void other;
  }
  edit(id) {
    const a = this.state.ans[id] || (id in this.state.mine ? { kind: 'mine' } : null), lines = a ? this.lines(id, a) : [...this.lines(id, { kind: 'ours' }), ...this.lines(id, { kind: 'theirs' })];
    this.setState({ editing: id, cur: id, peek: null, draft: lines.map((l) => text(l.s)).join('\n') });
  }
  save(e) { const id = this.state.editing; if (id) this.answer(id, { kind: 'mine' }, e, { mine: { ...this.state.mine, [id]: this.state.draft } }); }
  // Claude answers after a moment, and nothing it writes counts until someone takes it.
  ask(ids, after) {
    this.setState((s) => ({ work: { ...s.work, ...Object.fromEntries(ids.map((i) => [i, true])) }, editing: null, peek: null }));
    this.timers.push(setTimeout(() => this.setState((s) => ({ work: {}, got: { ...s.got, ...Object.fromEntries(ids.map((i) => [i, true])) }, ...(after ? after(s) : {}) })), 1700));
  }
  go(dir) {
    const s = this.state, open = IDS.filter((i) => !s.ans[i]), list = open.length ? open : IDS, at = IDS.indexOf(s.cur);
    const next = dir > 0 ? list.find((i) => IDS.indexOf(i) > at) || list[0] : [...list].reverse().find((i) => IDS.indexOf(i) < at) || list[list.length - 1];
    this.setState({ cur: next, peek: null }, () => {
      const el = this.scroller && this.scroller.querySelector('[data-c="' + next + '"]');
      if (el) this.scroller.scrollTop += el.getBoundingClientRect().top - this.scroller.getBoundingClientRect().top - 90;
    });
  }
  lines(id, a) {
    const c = D.conflicts[id];
    if (!a) return [];
    if (isSide(a.kind)) return c[a.kind].map((s) => ({ from: a.kind, s }));
    if (a.kind === 'both') return (a.swap ? ['theirs', 'ours'] : ['ours', 'theirs']).flatMap((k) => c[k].map((s) => ({ from: k, s })));
    if (a.kind === 'claude') return c.claude || [];
    return (this.state.mine[id] || '').split('\n').map((t) => ({ from: 'mine', s: [[t || ' ', 0]] }));
  }
  said(a) {
    if (!a) return '';
    return { ours: 'Kept ' + D.ours.poss, theirs: 'Kept ' + D.theirs.poss, both: this.state.opt === 'Today' ? 'Kept both' : a.swap ? 'Kept both, main first' : 'Kept both, feed-retries first', claude: "Kept Claude Code's", mine: 'Kept your own' }[a.kind];
  }
  onKey(e) {
    const s = this.state, opt = s.opt;
    if (/^(TEXTAREA|INPUT)$/.test(e.target.tagName) || e.metaKey || e.ctrlKey || e.altKey || opt === 'Today' || s.done) return;
    const id = opt === 'C' ? IDS[s.step] : s.cur, k = e.key;
    if (opt === 'C' && k === 'Enter') { e.preventDefault(); this.next(); return; }
    if (opt !== 'C' && (k === 'ArrowDown' || k === 'ArrowUp')) { e.preventDefault(); this.go(k === 'ArrowDown' ? 1 : -1); return; }
    if (!id) return;
    if (k === '1') this.check(id, 'ours');
    else if (k === '2') this.check(id, 'theirs');
    else if (k === '3') this.answer(id, { kind: 'both' });
    else if (k === 'e') { e.preventDefault(); this.edit(id); }
    else if (k === 'c') this.askOne(id);
  }
  askOne(id) { this.ask([id], this.state.opt === 'C' ? (s) => (D.conflicts[id].claude ? { ans: { ...s.ans, [id]: { kind: 'claude' } } } : {}) : null); }
  next() { const s = this.state; if (s.step >= IDS.length) { if (this.left() === 0) this.setState({ done: true }); return; } if (s.ans[IDS[s.step]]) this.setState({ step: s.step + 1, editing: null }); }
  left() { return IDS.filter((i) => !this.state.ans[i]).length; }

  view(id, n, of, number) {
    const s = this.state, c = D.conflicts[id], a = s.ans[id], opt = s.opt, cur = s.cur === id;
    const row = (cls, num) => (l, i) => ({ cls: 'cl ' + (typeof cls === 'function' ? cls(l) : cls), n: num ? num + i : '', segs: l.s.map((r) => ({ t: r[0], c: r[1] ? 'cw' : '' })) });
    const raw = (k) => c[k].map((x) => ({ from: k, s: x }));
    const from = (l) => ({ ours: 'ko', theirs: 'kt' })[l.from] || 'kc';
    const work = !!s.work[id], editing = s.editing === id, got = !!s.got[id], unsure = got && !c.claude;
    const on = (k) => !!a && (a.kind === k || (a.kind === 'both' && isSide(k)));
    const sides = a && a.kind === 'both' && a.swap ? ['theirs', 'ours'] : ['ours', 'theirs'];
    const ver = (k) => ({
      cls: 'ver ' + (SIDE[k] || 'c') + (on(k) ? ' on' : '') + (a && !on(k) ? ' shut' : ''), box: on(k) ? 'bx on' : 'bx', on: on(k), name: isSide(k) ? D[k].name : k === 'claude' ? 'Suggested by Claude Code' : 'Your own', side: isSide(k) ? SIDE[k] : '',
      say: isSide(k) ? D[k].hash + '  ' + D[k].subject : k === 'claude' ? c.why : '', show: !a || on(k), pick: (e) => this.check(id, k, e), label: 'Keep ' + (isSide(k) ? D[k].poss : k === 'claude' ? "Claude Code's" : 'your own'),
      lines: (isSide(k) ? raw(k) : this.lines(id, { kind: k })).map(row(isSide(k) ? SIDE[k] : '', 0)),
    });
    const versions = [...sides, ...(got && c.claude ? ['claude'] : []), ...(id in s.mine ? ['mine'] : [])].map(ver);
    const peek = s.peek && s.peek.id === id ? s.peek.kind : null, shown = peek ? { kind: peek } : a, result = this.lines(id, shown);
    const tall = Math.max(c.ours.length + c.theirs.length, 1) * 19;
    const seg = (k, name, side) => ({ name, dot: !!side, dcls: 'pt ' + side, mark: k === 'claude', cls: a && a.kind === k ? 'on' : '', pick: (e) => this.answer(id, a && a.kind === k ? null : { kind: k }, e), over: () => { if (!a) this.setState({ peek: { id, kind: k } }); }, out: () => { if (this.state.peek) this.setState({ peek: null }); } });
    const isC = opt === 'C', review = opt === 'D' && s.plan === 'review', flip = !!s.open[id];
    return {
      id, which: 'Conflict ' + n + ' of ' + of, n: IDS.indexOf(id) + 1, isConflict: true, isCode: false, isGap: false,
      isT: opt === 'Today', isA: opt === 'A' || (opt === 'D' && s.plan === 'hand'), isB: opt === 'B', isD: isC || (opt === 'D' && s.plan !== 'hand'), cur: cur && !isC,
      open: !a, kept: !!a, said: this.said(a), work, idle: !work, editing, reading: !editing, unsure: unsure && !a, why: c.why, canAsk: !work && !got && !editing, canEdit: !work && !editing,
      cardCls: 'ca' + (work ? ' work' : cur ? ' cur' : ''), slotCls: 'cb' + (cur ? ' cur' : ''), revCls: 'cd' + (cur && !isC ? ' cur' : ''),
      versions, both: !!a && a.kind === 'both', swap: (e) => this.answer(id, { kind: 'both', swap: !a.swap }, e),
      editWord: a && a.kind === 'mine' ? 'Edit' : 'Write Your Own', lead: a ? this.said(a) : unsure ? c.why : 'Keep one, or both',
      ask: () => this.askOne(id), edit: () => this.edit(id), cancel: () => this.setState({ editing: null }), save: (e) => this.save(e), draft: s.draft, rows: Math.max(2, s.draft.split('\n').length + 1),
      onDraft: (e) => this.setState({ draft: e.target.value }), onDraftKey: (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); this.save(); } if (e.key === 'Escape') this.setState({ editing: null }); },
      // Today
      ours: raw('ours').map(row('o', opt === 'Today' && !a ? number + 1 : 0)), theirs: raw('theirs').map(row('t', opt === 'Today' && !a ? number + 2 + c.ours.length : 0)), keepOurs: (e) => this.answer(id, { kind: 'ours' }, e), keepTheirs: (e) => this.answer(id, { kind: 'theirs' }, e), keepBoth: (e) => this.answer(id, { kind: 'both' }, e),
      undo: (e) => this.answer(id, null, e, { open: { ...s.open, [id]: false } }), sidesWord: flip ? 'Hide Sides' : 'Show Sides', flip: (e) => this.hold(e, { open: { ...s.open, [id]: !flip } }), showSides: !a || flip, keptLines: this.lines(id, a).map(row('', number)),
      // B
      segs: [seg('ours', D.ours.name, 'o'), seg('theirs', D.theirs.name, 't'), seg('both', 'Both', ''), ...(got && c.claude ? [seg('claude', 'Claude', '')] : []), ...(id in s.mine ? [seg('mine', 'Yours', '')] : [])],
      slot: 'cbb' + (peek ? ' peek' : ''), slotStyle: shown || editing ? (a || editing ? '' : `min-height:${tall}px`) : `min-height:${tall}px`, compare: !shown && !editing, shownLines: !!shown && !editing, result: result.map(row(from, a ? number : 0)), theirsTop: `top:${c.ours.length * 19}px`,
      hint: peek ? 'Click to keep this' : a ? '' : 'Both sides changed this',
      // D
      plain: (opt === 'D' && !review) || (isC && !a), proposed: review && !a && !!c.claude, asks: review && !a && !c.claude, took: (review || isC) && !!a, accept: (e) => this.answer(id, { kind: 'claude' }, e, { open: { ...s.open, [id]: false } }),
      answer: (a ? this.lines(id, a) : c.claude || []).map(row(from, number)), stack: review && (flip || (!a && !c.claude)), body: (review && !flip && (!!a || !!c.claude)) || (isC && !!a), change: (e) => isC ? this.setState({ away: false, step: IDS.indexOf(id) }) : this.hold(e, { open: { ...s.open, [id]: !flip }, cur: id }), changeWord: flip ? 'Hide Versions' : 'Change…',
    };
  }

  renderVals() {
    const s = this.state, opt = s.opt, isToday = opt === 'Today', left = this.left();
    const dark = s.theme === null ? !!(this.props.dark ?? __DARK__) : s.theme;
    const files = D.files.map((f) => {
      const ids = f.parts.filter((p) => p[0] === 'conflict').map((p) => p[1]), open = ids.filter((i) => !s.ans[i]).length;
      let n = 1, k = 0;
      const parts = f.parts.map((p) => {
        const base = { isCode: false, isGap: false, isConflict: false, isT: false, isA: false, isB: false, isD: false, lines: [] };
        if (p[0] === 'code') { const lines = p[1].map((t) => ({ cls: 'cl', n: n++, segs: [{ t: t || ' ', c: '' }] })); return { ...base, isCode: true, lines }; }
        if (p[0] === 'gap') { n += p[1]; return { ...base, isGap: true, words: p[1] + ' unmodified lines', ctx: p[2] }; }
        const id = p[1], v = this.view(id, ++k, ids.length, n), a = s.ans[id];
        const both = D.conflicts[id], said = opt === 'D' && s.plan === 'review' && both.claude;
        n += a ? this.lines(id, a).length : said ? said.length : isToday ? both.ours.length + both.theirs.length + 3 : both.ours.length;
        return { ...base, ...v };
      });
      const done = open === 0 && (!isToday || s.marked[f.key]), busy = ids.some((i) => s.work[i]);
      return {
        ...f, parts: isToday && done ? [] : parts, box: done ? 'bx on' : 'bx no', done, open: !(isToday && done), shut: isToday && done, letter: done ? 'M' : 'U', lcls: done ? 'fl lM' : 'fl red',
        left: open === 0 ? (isToday && !done ? 'No conflicts left' : '') : open === 1 ? '1 conflict' : open + ' conflicts', leftCls: open ? 'hot' : 'hot ok', hasLeft: open > 0 || (isToday && !done),
        canAsk: ids.some((i) => !s.ans[i] && !s.got[i]) && !busy && opt !== 'D' && opt !== 'C', ask: () => this.ask(ids.filter((i) => !s.ans[i] && !s.got[i]), isToday ? (x) => ({ ans: { ...x.ans, ...Object.fromEntries(ids.filter((i) => !x.ans[i] && D.conflicts[i].claude).map((i) => [i, { kind: 'claude' }])) } }) : null),
        canMark: isToday && open === 0 && !done, mark: () => this.setState({ marked: { ...s.marked, [f.key]: true } }),
        back: () => { if (done) this.setState({ marked: { ...s.marked, [f.key]: false }, ans: isToday ? s.ans : { ...s.ans, ...Object.fromEntries(ids.map((i) => [i, null])) } }); }, label: done ? 'Put the conflicts back' : 'Resolve the conflicts to stage this file',
      };
    });
    const unmerged = files.filter((f) => !f.done).length, ready = unmerged === 0 && !s.done, count = isToday ? unmerged : left;
    const plural = (n, one, many) => n + ' ' + (n === 1 ? one : many);
    const step = Math.min(s.step, IDS.length), cid = IDS[step], c = cid ? D.conflicts[cid] : null, a = cid ? s.ans[cid] : null;
    const runs = (l) => l.map((r) => ({ t: r[0], c: r[1] ? 'cw' : '' }));
    const ctx = (t) => ({ cls: 'cl x', segs: [{ t: t || ' ', c: '' }] });
    const card = (k) => { const on = !!a && (a.kind === k || a.kind === 'both'); return { cls: on ? 'cv1 on' : 'cv1', on, box: on ? 'bx on' : 'bx', name: D[k].name, side: SIDE[k], subject: D[k].subject, meta: D[k].who + ' · ' + D[k].when, key: k === 'ours' ? '1' : '2', pick: () => this.check(cid, k), lines: [...c.before.map(ctx), ...c[k].map((l) => ({ cls: 'cl ' + SIDE[k], segs: runs(l) })), ...c.after.map(ctx)] }; };
    const work = !!(cid && s.work[cid]), sure = IDS.filter((i) => !s.ans[i] && D.conflicts[i].claude), review = opt === 'D' && s.plan === 'review';
    const pill = (label, on, act) => ({ label, cls: on ? 'on' : '', act });
    const fileOf = (id) => D.files.find((f) => f.key === D.conflicts[id].file);
    return {
      theme: dark ? 'dk' : '', dev: TRY, opts: __OPTS__.map(([k, l]) => pill(l, k === opt, () => this.restart(k))), themes: [pill('Light', !dark, () => this.setState({ theme: false })), pill('Dark', dark, () => this.setState({ theme: true }))], again: () => this.restart(opt),
      onKey: (e) => this.onKey(e), setScroller: this.setScroller,
      flow: opt === 'C' && !s.done && !s.away, pane: opt !== 'C' || s.done || s.away, leave: () => this.setState({ away: true, editing: null }), awayBar: opt === 'C' && s.away && !s.done && left > 0, enter: () => this.setState({ away: false, step: Math.max(0, IDS.findIndex((i) => !s.ans[i])) }), enterWord: 'Resolve ' + plural(left, 'Conflict', 'Conflicts'), over: s.done, under: !s.done, files,
      stuck: !s.done && unmerged > 0, set: !s.done && unmerged === 0, finished: s.done, stuckWords: 'Merging · ' + (isToday ? plural(unmerged, 'conflict', 'conflicts') : plural(unmerged, 'file conflicts', 'files conflict')),
      goCls: ready ? 'go' : 'go off', goText: ready ? 'Commit Merge' : isToday ? plural(unmerged, 'Conflict Left', 'Conflicts Left') : plural(left, 'Conflict Left', 'Conflicts Left'), commit: () => { if (ready) this.setState({ done: true }); },
      isToday, isNew: !isToday, some: left > 0, none: left === 0, leftWords: plural(left, 'conflict left', 'conflicts left'), up: () => this.go(-1), down: () => this.go(1),
      // C
      steps: IDS.map((i, n) => ({ cls: (s.ans[i] ? 'was' : '') + (n === step ? ' now' : ''), label: 'Conflict ' + (n + 1), go: () => this.setState({ step: n, editing: null }) })), stepWords: step < IDS.length ? (step + 1) + ' of ' + IDS.length : 'Ready to commit',
      asking: !!cid, sum: !cid, cName: c ? fileOf(cid).name : '', cDir: c ? fileOf(cid).dir + ' · line ' + c.line : '', cards: c ? [card('ours'), card('theirs')] : [],
      resLines: c && a ? this.lines(cid, a).map((l) => ({ cls: 'cl ' + (({ ours: 'ko', theirs: 'kt' })[l.from] || 'kc'), segs: runs(l.s) })) : [], hasRes: !!a && s.editing !== cid && !work, noRes: !a && s.editing !== cid && !work, resWork: work, resEdit: !!cid && s.editing === cid,
      resSay: a ? (a.kind === 'claude' ? c.why : this.said(a)) : '', resHint: c && s.got[cid] && !c.claude ? c.why + ' Pick one.' : 'Pick a side, or press 3 for both.', draft: s.draft, onDraft: (e) => this.setState({ draft: e.target.value }), rows: Math.max(2, s.draft.split('\n').length),
      onDraftKey: (e) => { if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) { e.preventDefault(); this.save(); } if (e.key === 'Escape') this.setState({ editing: null }); }, cancel: () => this.setState({ editing: null }), save: () => this.save(),
      keepBoth: () => this.answer(cid, a && a.kind === 'both' ? null : { kind: 'both' }), cEdit: () => this.edit(cid), cAsk: () => this.askOne(cid), canBack: step > 0, goBack: () => this.setState({ step: step - 1, editing: null }), goNext: () => this.next(),
      nextCls: a || !cid ? 'btn go1' : 'btn dim', nextWord: !cid ? 'Commit Merge' : step === IDS.length - 1 ? 'Review' : 'Next', bothCls: 'btn',
      summary: IDS.map((i, n) => ({ name: fileOf(i).name, line: 'line ' + D.conflicts[i].line, said: this.said(s.ans[i]) || 'Not resolved', cls: s.ans[i] ? '' : 'red', code: this.lines(i, s.ans[i]).map((l) => text(l.s).trim()).join(' '), go: () => this.setState({ step: n }) })), canFinish: left === 0,
      // D
      isD: opt === 'D', planAsk: opt === 'D' && s.plan === 'ask', planWork: opt === 'D' && s.plan === 'work', planReview: review && left > 0, sure: sure.length > 1, sureWord: 'Accept Both', sureSay: left === 1 && !sure.length ? 'One conflict needs you' : sure.length === 2 ? 'Claude Code resolved 2 of 3 conflicts. One needs you.' : 'Claude Code resolved 2 of 3 conflicts',
      askAll: () => { this.setState({ plan: 'work' }); this.ask(IDS, () => ({ plan: 'review' })); }, byHand: () => this.setState({ plan: 'hand' }), stop: () => { this.timers.forEach(clearTimeout); this.setState({ plan: 'ask', work: {} }); },
      takeAll: () => this.setState({ ans: { ...s.ans, ...Object.fromEntries(sure.map((i) => [i, { kind: 'claude' }])) }, cur: 'c3', open: {} }),
    };
  }
}
"""


def lines(name: str = "p.lines") -> str:
    """A run of lines, each with its bar, its number and its text."""
    run = each("l.segs", "g", '<span class="{{g.c}}">{{g.t}}</span>', 2)
    return each(name, "l", '<div class="{{l.cls}}"><i></i><span>{{l.n}}</span><code>' + run + "</code></div>", 2)


def spans(name: str) -> str:
    """The same inside a button, where only spans are allowed."""
    run = each("l.segs", "g", '<span class="{{g.c}}">{{g.t}}</span>', 2)
    return each(name, "l", '<span class="{{l.cls}}"><i></i><span>{{l.n}}</span><code>' + run + "</code></span>", 2)


CLAUDE = icon("claude", "s")
WARN = icon("triangle-alert", "s")
CHECK = icon("check")


def btn(words: str, act: str, cls: str = "", lead: str = "", key: str = "") -> str:
    tail = f'<span class="key">{key}</span>' if key else ""
    return f'<button class="btn {cls}" type="button" onClick="{{{{{act}}}}}">{lead}{words}{tail}</button>'


def editor(where: str = "p.") -> str:
    return (f'<textarea class="ed" aria-label="Your own lines" spellcheck="false" rows="{{{{{where}rows}}}}" value="{{{{{where}draft}}}}" onChange="{{{{{where}onDraft}}}}" onKeyDown="{{{{{where}onDraftKey}}}}"></textarea>')


def versions() -> str:
    return each("p.versions", "v", (
        '<button class="{{v.cls}}" type="button" aria-pressed="{{v.on}}" aria-label="{{v.label}}" onClick="{{v.pick}}">'
        f'<span class="vh"><span class="{{{{v.box}}}}">{sc("v.on", CHECK)}</span><b class="{{{{v.side}}}}">{{{{v.name}}}}</b><span class="mu cut">{{{{v.say}}}}</span></span>'
        + sc("v.show", f'<span class="vb cbl">{spans("v.lines")}</span>') + "</button>"), 2)


def today_part() -> str:
    b = lambda words, act, cls="": f'<button class="bb {cls}" type="button" onClick="{{{{p.{act}}}}}">{words}</button>'
    left = (sc("p.open", f'<span class="bl">{WARN}{{{{p.which}}}}</span>') + sc("p.kept", f'<span class="bl ok">{icon("check", "s")}{{{{p.said}}}}<span style="margin-left:3px">{{{{p.which}}}}</span></span>'))
    buttons = (sc("p.open", b("Keep feed-retries's", "keepOurs", "o") + b("Keep main's", "keepTheirs", "t") + b("Keep Both", "keepBoth") + b("Edit…", "edit"))
               + sc("p.kept", b("{{p.sidesWord}}", "flip") + b("Undo", "undo", "link")))
    pop = sc("p.editing", '<div class="edp"><div class="b">Resolve {{p.which}}</div><div class="mu" style="font-size:12px">Edit the combined content from both sides to resolve this conflict. Changes apply only to this conflict.</div>'
             + editor().replace('class="ed"', 'class="ed" style="padding:6px 8px;border-radius:4px"') + '<div class="row"><span class="sp"></span>' + btn("Cancel", "p.cancel") + btn("Apply Resolution", "p.save", "go1") + "</div></div>")
    side = lambda cls, s: f'<div class="sdl {cls}"><b class="{cls}">{s["name"]}</b><span class="cut">{s["hash"]} {esc(s["subject"])}</span></div>'
    return (f'<div class="now" data-c="{{{{p.id}}}}"><div class="bnd">{left}<span class="sp"></span>{buttons}{pop}</div>'
            + sc("p.kept", f'<div class="cbl">{lines("p.keptLines")}</div>')
            + sc("p.showSides", side("o", OURS) + f'<div class="cbl">{lines("p.ours")}</div>' + side("t", THEIRS) + f'<div class="cbl">{lines("p.theirs")}</div>') + "</div>")


def foot() -> str:
    """The row under the versions: what's kept, and the ways out that aren't
    one of the versions."""
    return ('<div class="cft">'
            + sc("p.work", f'{wk.mark("work")}<span class="shim">Claude Code is reading both sides…</span>')
            + sc("p.editing", '<span>Your own lines</span><span class="sp"></span>' + btn("Cancel", "p.cancel") + btn("Keep These", "p.save", "go1"))
            + sc("p.canEdit", '<span class="cut">{{p.lead}}</span>' + sc("p.both", btn("Swap", "p.swap", "ghost", icon("arrow-up-down"))) + '<span class="sp"></span>' + btn("{{p.editWord}}", "p.edit", "ghost")
                 + sc("p.canAsk", btn("Ask Claude", "p.ask", "ghost ag1", CLAUDE)))
            + "</div>")


def a_part() -> str:
    return (f'<div class="{{{{p.cardCls}}}}" data-c="{{{{p.id}}}}">{versions()}'
            + sc("p.editing", f'<div style="border-bottom:1px solid var(--line)">{editor()}</div>') + foot() + "</div>")


def b_part() -> str:
    seg = each("p.segs", "g", ('<button class="{{g.cls}}" type="button" onClick="{{g.pick}}" onMouseEnter="{{g.over}}" onMouseLeave="{{g.out}}">'
                               + sc("g.dot", '<span class="{{g.dcls}}"></span>') + sc("g.mark", CLAUDE) + "{{g.name}}</button>"), 3)
    head = (f'<div class="cbh"><div class="seg x">{seg}</div><span class="mu cut">{{{{p.hint}}}}</span><span class="sp"></span>'
            + sc("p.work", f'{wk.mark("work")}<span class="shim">Asking Claude…</span>')
            + sc("p.editing", btn("Cancel", "p.cancel") + btn("Keep These", "p.save", "go1"))
            + sc("p.canEdit", sc("p.both", btn("Swap", "p.swap", "ghost", icon("arrow-up-down"))) + btn("Edit", "p.edit", "ghost") + sc("p.canAsk", btn("Ask Claude", "p.ask", "ghost ag1", CLAUDE))) + "</div>")
    slot = ('<div class="{{p.slot}} cbl" style="{{p.slotStyle}}">'
            + sc("p.compare", f'<span class="tag o" style="top:0">{OURS["name"]}</span><span class="tag t" style="{{{{p.theirsTop}}}}">{THEIRS["name"]}</span>' + lines("p.ours") + lines("p.theirs"))
            + sc("p.shownLines", lines("p.result")) + sc("p.editing", editor()) + "</div>")
    return f'<div class="{{{{p.slotCls}}}}" data-c="{{{{p.id}}}}">{head}{slot}</div>'


def d_part() -> str:
    head = (sc("p.plain", f'<div class="cdh">{WARN.replace("i s", "i s red")}<span class="say">Both sides changed this</span><span class="sp"></span>' + sc("p.work", wk.mark("work") + '<span class="shim">Reading both sides…</span>') + "</div>")
            + sc("p.proposed", f'<div class="cdh">{CLAUDE}<span class="say">{{{{p.why}}}}</span><span class="sp"></span>{btn("{{p.changeWord}}", "p.change", "ghost")}{btn("Accept", "p.accept", "go1")}</div>')
            + sc("p.asks", f'<div class="cdh q">{icon("circle-alert", "wait")}<span class="say">{{{{p.why}}}}</span></div>')
            + sc("p.took", f'<div class="cdh">{icon("check", "s k1")}<span class="say mu">{{{{p.said}}}}</span><span class="sp"></span>{btn("{{p.changeWord}}", "p.change", "ghost")}</div>'))
    return (f'<div class="{{{{p.revCls}}}}" data-c="{{{{p.id}}}}">{head}'
            + sc("p.plain", f'<div class="cbl">{lines("p.ours")}{lines("p.theirs")}</div>')
            + sc("p.body", f'<div class="cbl">{lines("p.answer")}</div>') + sc("p.stack", versions()) + "</div>")


def file_block() -> str:
    split = (f'<span class="dsc sm"><button class="dw" type="button" onClick="{{{{f.ask}}}}">{CLAUDE}Resolve</button>'
             f'<button class="cv" type="button" aria-label="Choose the agent">{icon("chevron-down", "xxs")}</button></span>')
    head = (f'<div class="fhd"><button class="{{{{f.box}}}}" type="button" aria-label="{{{{f.label}}}}" onClick="{{{{f.back}}}}">{sc("f.done", CHECK)}</button>'
            f'<span class="fnm">{sc("f.open", icon("chevron-down", "xs"))}{sc("f.shut", icon("chevron-right", "xs"))}<span class="{{{{f.lcls}}}}">{{{{f.letter}}}}</span><span class="fn cut">{{{{f.name}}}}</span><span class="ff cut">{{{{f.dir}}}}</span></span>'
            + sc("f.hasLeft", '<span class="{{f.leftCls}}">{{f.left}}</span>') + sc("f.canAsk", split) + sc("f.canMark", btn("Mark Resolved", "f.mark", "go1")) + ib("ellipsis", "More for this file", "n") + "</div>")
    parts = each("f.parts", "p", (
        sc("p.isCode", f'<div class="cbl">{lines()}</div>')
        + sc("p.isGap", f'<div class="gap st">{icon("chevrons-up-down")}<span>{{{{p.words}}}}</span><span class="ctx cut">{{{{p.ctx}}}}</span></div>')
        + sc("p.isT", today_part()) + sc("p.isA", a_part()) + sc("p.isB", b_part()) + sc("p.isD", d_part())), 5)
    minus = lambda m: f'<span class="minus">−{m}</span>' if m else ""
    clean = "".join(
        f'<div class="fhd"><button class="bx on" type="button" aria-label="Unstage {n}">{CHECK}</button><span class="fnm">{icon("chevron-right", "xs")}<span class="fl l{l}">{l}</span><span class="fn cut">{n}</span><span class="ff cut">src/feeds</span></span>'
        f'<span class="cn"><span class="plus">+{p}</span>{minus(m)}</span>{ib("ellipsis", "More for this file", "n")}</div>'
        for l, n, p, m in (("A", "errors.ts", 9, 0), ("M", "fetch.ts", 6, 2)))
    return each("files", "f", f'<div class="fb">{head}{parts}</div>', 2) + clean


def message_box() -> str:
    return ('<div class="mbw oa"><div class="mb"><div class="txt mtx"><div class="sj"><span>Merge branch \'main\' into feed-retries</span><span class="n">37</span></div></div>'
            f'<div class="tools mrow">{ch.SHIELD}<span class="sp"></span><span class="{{{{goCls}}}}"><button type="button" onClick="{{{{commit}}}}">{{{{goText}}}}</button>'
            f'<button class="cv" type="button" aria-label="More ways to commit">{icon("chevron-down", "xxs")}</button></span></div></div></div>')


def toolbar() -> str:
    """Today it counts the files. In the options it says how many conflicts are
    left, with the arrows that go from one to the next."""
    arrows = (f'<button class="ib n" type="button" aria-label="Previous conflict" onClick="{{{{up}}}}">{icon("chevron-up")}</button>'
              f'<button class="ib n" type="button" aria-label="Next conflict" onClick="{{{{down}}}}">{icon("chevron-down")}</button>')
    lead = (sc("isToday", f'<button class="bx part" type="button" aria-label="Stage All">{icon("minus")}</button><button class="tl" type="button">4 files<span class="plus num">+22</span><span class="minus num">−4</span>{icon("chevron-down", "xxs")}</button>')
            + sc("isNew", sc("some", f'<span class="left">{WARN}{{{{leftWords}}}}</span>{arrows}') + sc("none", f'<span class="left ok">{icon("check", "s")}No conflicts left</span>')
                 + f'<span class="dt"></span><button class="tl" style="margin-left:0" type="button">4 files{icon("chevron-down", "xxs")}</button>'))
    return (f'<div class="tb">{lead}{ch.SPACE}' + ib("columns-2", "Side by side", "n") + ib("chevrons-down-up", "Fold every file", "n") + ib("search", "Find in the changes", "n")
            + ib("maximize-2", "Hide history", "n") + ib("ellipsis", "More", "n") + "</div>")


def d_strip() -> str:
    away = sc("awayBar", f'<div class="dst"><span class="cut">Finish resolving to commit the merge.</span><span class="sp"></span>{btn("{{enterWord}}", "enter", "go1")}</div>')
    return away + sc("isD", (
        sc("planAsk", f'<div class="dst"><span class="big"><b class="b">Claude Code can resolve these</b><span class="mu">It reads both sides, and you check each answer.</span></span><span class="sp"></span>'
           + btn("I'll Do It", "byHand") + btn("Resolve 3 Conflicts", "askAll", "go1") + "</div>")
        + sc("planWork", f'<div class="dst">{wk.mark("work")}<span class="shim">Claude Code is resolving 3 conflicts…</span><span class="sp"></span>{btn("Stop", "stop")}</div>')
        + sc("planReview", f'<div class="dst">{CLAUDE}<span class="cut">{{{{sureSay}}}}</span><span class="sp"></span>{sc("sure", btn("{{sureWord}}", "takeAll"))}</div>')))


def flow() -> str:
    """C, which takes the whole width beside the sidebar until it's finished."""
    steps = each("steps", "x", '<button class="{{x.cls}}" type="button" aria-label="{{x.label}}" onClick="{{x.go}}"><i></i></button>', 3)
    top = (f'<div class="cct"><b class="b">Merging main into feed-retries</b><span class="stp">{steps}</span><span class="mu num">{{{{stepWords}}}}</span><span class="sp"></span>'
           f'<button class="ib n" type="button" aria-label="Leave this for later" onClick="{{{{leave}}}}">{icon("x")}</button></div>')
    card = each("cards", "k", (
        '<button class="{{k.cls}}" type="button" aria-pressed="{{k.on}}" onClick="{{k.pick}}">'
        f'<span class="h" style="width:100%"><span class="{{{{k.box}}}}">{sc("k.on", CHECK)}</span><b class="{{{{k.side}}}}">{{{{k.name}}}}</b><span class="sp"></span><span class="key">{{{{k.key}}}}</span></span>'
        '<span class="d cut">{{k.subject}}<br>{{k.meta}}</span>' + f'<span class="k cbl">{spans("k.lines")}</span></button>'), 2)
    result = ('<div class="res"><div class="h">Result<span class="mu cut">{{resSay}}</span><span class="sp"></span>' + sc("resEdit", btn("Cancel", "cancel") + btn("Keep These", "save", "go1")) + '</div>'
              + sc("hasRes", f'<div class="k cbl">{lines("resLines")}</div>') + sc("noRes", '<div class="k"><div class="hint">{{resHint}}</div></div>')
              + sc("resWork", f'<div class="k"><div class="hint row">{wk.mark("work")}<span class="shim">Claude Code is reading both sides…</span></div></div>') + sc("resEdit", editor("")) + "</div>")
    one = sc("asking", f'<div class="ccq"><h2>{{{{cName}}}}</h2><span class="mu">{{{{cDir}}}}</span></div><div class="ccg">{card}</div>{result}')
    rows = each("summary", "r", '<button class="sumr" type="button" onClick="{{r.go}}"><span style="width:86px;flex:none" class="m">{{r.name}}</span><span class="mu num" style="width:52px;flex:none">{{r.line}}</span><span class="{{r.cls}}" style="width:196px;flex:none">{{r.said}}</span><span class="mono mu cut" style="font-size:12px">{{r.code}}</span></button>', 3)
    end = sc("sum", f'<div class="ccq"><h2>Every conflict is resolved</h2><span class="mu">Click one to change it.</span></div><div class="res">{rows}</div>'
             '<div class="res"><div class="txt" style="min-height:56px"><div class="sj"><span>Merge branch \'main\' into feed-retries</span></div></div></div>')
    bottom = ('<div class="ccf">' + sc("canBack", btn("Back", "goBack", "ghost")) + '<span class="sp"></span>'
              + sc("asking", btn("Keep Both", "keepBoth", "", "", "3") + btn("Edit", "cEdit", "", "", "E") + btn("Ask Claude", "cAsk", "ag1", CLAUDE, "C") + '<span class="vs"></span>')
              + '<button class="{{nextCls}}" type="button" onClick="{{goNext}}">{{nextWord}}<span class="key">↩</span></button></div>')
    return f'<div class="cc">{top}<div class="ccb">{one}{end}</div>{bottom}</div>'


def merge_history() -> str:
    """History with main one commit further on, which is what's being merged."""
    live = (sc("stuck", f'{WARN.replace("i s", "i s red")}<span class="red">{{{{stuckWords}}}}</span>') + sc("set", '<span class="mu">Merging · ready to commit</span>') + sc("finished", '<span class="mu">Committed the merge</span>'))
    rows = mb.history_rows(live=live)
    at = next(i for i, r in enumerate(rows) if r.id == "feed2")
    rows.insert(at, wk.Row("main2", 3, 0, THEIRS["subject"], ["m"], THEIRS["who"], THEIRS["when"], "1 h", THEIRS["hash"], wk.badge("main", "origin")))
    for r in rows:
        if r.id == "m":
            r.badges = ""
    return wk.history(rows, "w-feed", False, 32)


def title_row() -> str:
    state = sc("stuck", f'<span class="left">{WARN}{{{{stuckWords}}}}</span>') + sc("set", '<span class="mu">Merging · ready to commit</span>')
    return re.sub(r'<button class="sync act".*?</button>', state, mb.title_row(), count=1)


def body(tried: bool) -> str:
    graph = f'<div class="mid" style="flex:none;width:{GRAPH}px"><div class="hist grow">{merge_history()}</div></div>'
    over = f'<div class="blank">{icon("circle-check")}<div><div class="b" style="color:var(--tx)">Committed the merge</div>Start again to try another way through.</div>{btn("Start Again", "again")}</div>'
    pane = (f'<div class="pane bl">{sc("over", over)}'
            + sc("under", message_box() + d_strip() + toolbar() + f'<div class="scr" ref="{{{{setScroller}}}}">{file_block()}</div>') + "</div>")
    main = f'<div class="main">{title_row()}<div style="flex:1;min-height:0;display:flex">{sc("pane", graph + pane)}{sc("flow", flow())}</div></div>'
    dev = ""
    if tried:
        pills = lambda n: each(n, "x", '<button class="{{x.cls}}" type="button" onClick="{{x.act}}">{{x.label}}</button>', 3)
        dev = f'<div class="dev">{pills("opts")}<span class="sp"></span>{pills("themes")}<span class="vs"></span><button type="button" onClick="{{{{again}}}}">Start Again</button></div>'
    return f'<div class="w {{{{theme}}}} wrap" tabIndex="0" onKeyDown="{{{{onKey}}}}">{dev}<div class="win" style="width:{W}px;height:{H}px">{main}</div></div>'


def proto(file: str, title: str, option: str, moment: str, note: str, dark: bool = False, tried: bool = False) -> Board:
    h = H + (44 if tried else 0)
    script = (JS.replace("__DATA__", json.dumps(data(), ensure_ascii=False)).replace("__OPTION__", json.dumps(option)).replace("__MOMENT__", json.dumps(moment))
              .replace("__TRY__", "true" if tried else "false").replace("__DARK__", "true" if dark else "false").replace("__OPTS__", json.dumps(list(OPTIONS.items()), ensure_ascii=False)))
    html = wk.page(title, body(tried), W, h, script, ch.CSS + mb.CSS + CSS, dark=dark)
    return Board(file, title, W, h, html, interactive=True, note=note)


# ---------------------------------------------------------------- A's card in every state


def still(cls: str, runs, n: str = "") -> str:
    return "".join(f'<div class="cl {cls}"><i></i><span>{n}</span><code>' + "".join(f'<span class="{"cw" if m else ""}">{esc(t)}</span>' for t, m in r) + "</code></div>" for r in runs)


def still_ver(side: str, name: str, say: str, runs, state: str = "", hover: bool = False) -> str:
    on = state == "on"
    bx = f'<span class="bx{" on" if on else ""}"{" style=" + chr(34) + "border-color:var(--act);background:var(--pale)" + chr(34) if hover else ""}>{CHECK if on else ""}</span>'
    inner = "" if state == "shut" else f'<div class="vb cbl">{still(side if side in "ot" else "", runs)}</div>'
    return (f'<div class="ver {side} {state}"><div class="vh">{bx}<b class="{side if side in "ot" else ""}">{esc(name)}</b><span class="mu cut">{esc(say)}</span></div>{inner}</div>')


def still_foot(lead: str, buttons: str = "", mark: str = "") -> str:
    return f'<div class="cft">{mark}{lead}<span class="sp"></span>{buttons}</div>'


def sheet(dark: bool) -> Board:
    c = CONFLICTS["c2"]
    ours, theirs = marked(c["base"], c["ours"]), marked(c["base"], c["theirs"])
    claude = [[[t, 0]] for _, t in c["claude"]]
    o = lambda state="", hover=False: still_ver("o", OURS["name"], f'{OURS["hash"]}  {OURS["subject"]}', ours, state, hover)
    t = lambda state="", hover=False: still_ver("t", THEIRS["name"], f'{THEIRS["hash"]}  {THEIRS["subject"]}', theirs, state, hover)
    b = lambda words, cls="ghost", lead="": f'<button class="btn {cls}" type="button">{lead}{words}</button>'
    ways = b("Write Your Own") + b("Ask Claude", "ghost ag1", CLAUDE)
    word = lambda s: f'<span class="cut">{s}</span>'
    gone = [[["const RETRY_AFTER = 5 * MINUTE;", 0]], [["export function retryAt(feed: Feed) {", 0]]]
    cells = [
        ("Nothing kept yet", "Both versions in full, with the words each one changed marked. The ring says which conflict the keys act on.", "cur", o() + t() + still_foot(word("Keep one, or both"), ways)),
        ("Pointer on a version", "Its check fills with pale orange, as a file's does. The whole version is the button, so there's nothing small to aim for.", "cur", o("", True) + t() + still_foot(word("Keep one, or both"), ways)),
        ("One kept", "What you kept stands on the file's own white. The other folds to its name, and its check still adds it.", "cur", o("on") + t("shut") + still_foot(word("Kept feed-retries's"), ways)),
        ("Both kept", "In the order they'll have in the file. Swap turns them around.", "", o("on") + t("on") + still_foot(word("Kept both, feed-retries first") + b("Swap", "ghost", icon("arrow-up-down")), ways)),
        ("Claude Code at work", "The card gets the agent's orange line while it reads.", "work", o() + t() + still_foot('<span class="shim">Claude Code is reading both sides…</span>', "", wk.mark("work"))),
        ("Claude Code's answer", "One more version, with why in a sentence. It isn't checked for you, so nothing it wrote counts until you take it.", "cur", o() + t() + still_ver("c", "Suggested by Claude Code", c["why"], claude) + still_foot(word("Keep one, or both"), b("Write Your Own"))),
        ("Writing your own", "In the card rather than in a box over it, starting from both sides. ⌘↩ keeps it.", "cur",
         o() + t() + f'<div class="cbl" style="border-bottom:1px solid var(--line);padding:5px 0 7px">{still("", ours + theirs)}</div>' + still_foot(word("Your own lines"), b("Cancel", "") + b("Keep These", "go1"))),
        ("A file one side deleted", "Today this shows a patch and leaves the choice to the file's menu. Here it's the same two checks, and one of them is the deletion.", "cur",
         still_ver("o", "feed-retries", "80027bbe  Deleted retry.ts", [[["This side deleted the file", 0]]]) + still_ver("t", "main", "5be2c7d1  Changed 2 lines", gone) + still_foot(word("Keep one"))),
        ("In a rebase", "The names say where each side came from, as decision 60 has them, so ours and theirs never come up.", "cur",
         still_ver("o", "origin/main", "5be2c7d1  What you're rebasing onto", theirs) + still_ver("t", "80027bbe", "Your commit: Retry failed feeds with exponential backoff", ours) + still_foot(word("Keep one, or both"), ways)),
        ("An answer Claude Code won't give", "When the two sides disagree and neither says why, it says so and leaves the choice to you.", "cur",
         still_ver("o", OURS["name"], f'{OURS["hash"]}  {OURS["subject"]}', marked(CONFLICTS["c3"]["base"], CONFLICTS["c3"]["ours"])) + still_ver("t", THEIRS["name"], f'{THEIRS["hash"]}  {THEIRS["subject"]}', marked(CONFLICTS["c3"]["base"], CONFLICTS["c3"]["theirs"]))
         + still_foot(word(CONFLICTS["c3"]["why"]), "", CLAUDE)),
    ]
    inner = "".join(f'<div><div class="lb1">{esc(a)}</div><div class="ds1">{esc(n)}</div><div class="ca {cls}">{card}</div></div>' for a, n, cls, card in cells)
    w, h = 1424, 1600
    name = "Dark" if dark else "Light"
    page = wk.page(f"A's card, {name.lower()}", f'<div class="w {{{{theme}}}}"><div class="csheet" style="width:{w}px;height:{h}px;border-radius:12px">{inner}</div></div>', w, h,
                   wk.PLAIN_SCRIPT.replace("this.props.dark ?", "(this.props.dark ?? true) ?") if dark else wk.PLAIN_SCRIPT, ch.CSS + mb.CSS + CSS, dark=dark)
    return Board(f"Cn-States-{name}.dc.html", f"A's card in every state, {name.lower()}", w, h, page,
                 note="The dark appearance uses decision 60's lighter blue and purple." if dark else
                 "A deletion and a rebase use the same card. Decision 60's names stay, so every kind of stop reads the same way.")


# ---------------------------------------------------------------- the page

START = {
    "Today": "What's in the app now, at the moment the merge stops. The buttons sit at the band's right end, away from the lines they keep, and the two that matter most look the same but for their color. Keep Both would leave two lines that declare report here, and nothing hints at it. After the last conflict there's still Mark Resolved on each file, then Commit Merge.",
    "A": "Each conflict is a card with its two versions, and each version is one big button with a check, the same check that stages a file. Checked means it goes in the commit. Check both to keep both. Click it again to take it out, so there's no Undo to look for. The words each side changed are marked, which today's band doesn't show.",
    "B": "The conflict takes one place in the file, with a switch over it. Rest the pointer on a name to see the file with that version in it, and click to keep it. It's the smallest on screen and the file always reads as it will be, but once you've switched you see one side at a time, so comparing means going back and forth.",
    "C": "Resolving takes the window until it's finished: one conflict, both versions side by side with who wrote them, the result under them, and Return to go on. It's the clearest for a long merge and the best with the keyboard. But it hides history and the rest of the file, and for one small conflict it's a lot of ceremony.",
    "D": "It starts by offering the agent. You read answers rather than conflicts, and do it by hand only if you'd rather. It's the fastest when the answers are good, but it needs an agent switched on, costs a request for each merge, and gives the plain way second place.",
}
HALF = {
    "Today": "The first conflict is kept, with Show Sides and Undo in its band. The second is still open.",
    "A": "The first has both imports. For the second neither side is right alone, so Claude Code was asked, and its answer is one more version to check, with why in a sentence. Nothing it wrote counts until you check it.",
    "B": "The pointer is on feed-retries for the second conflict, so its lines show in pale orange, the color of what a click would keep. The first is settled on Both.",
    "C": "The second conflict, with Claude Code's answer in Result. Return accepts it and goes to the last one. After that comes a list of what was kept, with Commit Merge.",
    "D": "Claude Code resolved two and left the third, since nothing says whether 4 or 12 is right. The bar beside each line says which side it came from. Change… opens the versions, as in A.",
}


def all_boards() -> list[list[Board]]:
    row = lambda moment, notes, tag: [proto(f"Cn-{k}-{tag}.dc.html", name + (" (the one I'd pick)" if k == "A" and moment == "start" else ""), k, moment, notes[k]) for k, name in OPTIONS.items()]
    return [
        row("start", START, "Start"),
        row("half", HALF, "Half"),
        [proto("Cn-Try.dc.html", "Try it", "A", "start",
               "Press Play. The dark bar switches between today and the four options, and each starts the merge again. Click into the window first to use the keys: 1 and 2 keep a side, 3 keeps both, E edits, C asks Claude Code, and the up and down arrows go from one conflict to the next. Claude Code takes about two seconds, and its answers are written in advance.", tried=True)],
        [sheet(False), sheet(True)],
        [proto("Cn-A-Dark.dc.html", "A, dark", "A", "half", "The second row's A in the dark appearance.", dark=True)],
    ]


TITLES = ["Resolving conflicts, again", "Halfway through", "Try it", "A in every state", "A in the dark"]

INTROS = [
    "You said on December 21, 2026 that you're not in love with what A above became, so these are four other ways to answer a conflict, beside what's in the app. They all merge main into feed-retries, which stops on three conflicts in two files, one of each kind: both sides belong, the two have to be combined, and one side has to win. The pane, the message box and history are today's.",
    "Each one with the first conflict resolved and the second in hand.",
    "The same merge from start to finish, in each option and in today's.",
    "Everything A's card can show, light and dark.",
    "A halfway through, dark.",
]

EXTRA_NOTES = {
    "nCnPick": {
        "x": 1080, "row": 0, "w": 900, "fill": "green",
        "text": "I'd build A. The check already means “this goes in the commit” everywhere else in the pane, so there's nothing new to learn, and it takes the place of Keep, Keep Both, Undo, Show Sides and Mark Resolved. An agent's answer fits as one more version, which leaves room for D's bar at the top later. From B I'd take the idea that the file reads as it will be, which A does by folding the side you left out. C is worth having only if you often get merges with ten or more conflicts.",
    },
    "nCnShared": {
        "x": 2060, "row": 0, "w": 900,
        "text": "All four change these things too. Mark Resolved goes: when a file's last conflict has an answer, its dashed box becomes a checked one and Roga runs git add. Unchecking it puts the conflicts back, with git update-index --unresolve. The pane says how many conflicts are left, with arrows to the next one, where today it counts files. The words each side changed are marked, against what both started from, which git merge-file --diff3 gives without touching the file. I tried both commands on git 2.54. And your own lines are typed in place rather than in a box over the diff.",
    },
    "nCnDecide": {
        "x": 3040, "row": 0, "w": 900, "fill": "orange",
        "text": "For you to decide: whether Mark Resolved can go. Decision 60 kept it as a separate step so someone looks over the whole file before it counts. Here the check is that step for each conflict, an agent's answer never checks itself, and Commit Merge is the last look. A would also replace decision 140's band. The costly parts are cards and typing inside a diff that can't be edited today (decision 9). A jj workspace has no index, so there a file would only show that nothing's left.",
    },
}


def page_bottom(canvas: dict) -> int:
    """Where what's already on the page ends, so the new rows go under it."""
    low = 0
    for k, v in canvas["boards"].items():
        if v.get("page") == PAGE_ID and not OWN.match(k):
            low = max(low, v["y"] + v["h"])
    for k, v in canvas["notes"].items():
        if v.get("page") == PAGE_ID and not OWN.match(k):
            low = max(low, v["y"] + 400)
    return low


@click.command()
@click.option("--out", "out", type=click.Path(file_okay=False, path_type=Path), required=True, help="The folder that holds project/.")
@click.option("--canvas", "canvas", type=click.Path(dir_okay=False, exists=True, path_type=Path), help="A canvas.json to add the boards to.")
def main(out: Path, canvas: Path | None) -> None:
    """Write the conflict boards, and optionally merge them into a canvas.json."""
    rows = all_boards()
    project = out / "project"
    project.mkdir(parents=True, exist_ok=True)
    for b in (b for r in rows for b in r):
        (project / b.file).write_text(b.html)
        click.echo(f"{b.file}  {b.w}×{b.h}  {len(b.html) // 1024} KB")
    if not canvas:
        return
    index = json.loads(canvas.read_text())
    boards: dict[str, dict] = {}
    notes: dict[str, dict] = {}
    tops: list[int] = []
    y = (page_bottom(index) + 900 + 99) // 100 * 100
    for n, row in enumerate(rows):
        tops.append(y)
        width = sum(b.w for b in row) + 80 * (len(row) - 1)
        notes[f"tCn{n}"] = {"x": 0, "y": y - 560, "text": TITLES[n], "kind": "title1", "maxW": max(width, 2000), "page": PAGE_ID}
        notes[f"nCn{n}"] = {"x": 0, "y": y - 380, "w": 1000, "text": INTROS[n], "page": PAGE_ID}
        x = 0
        for b in row:
            boards[b.file] = {"x": x, "y": y, "w": b.w, "h": b.h, "page": PAGE_ID, "title": b.title, **({"is_interactive": True} if b.interactive else {})}
            notes["nCn" + re.sub(r"[^A-Za-z0-9]", "", b.file.removesuffix(".dc.html").removeprefix("Cn-"))] = {
                "x": x, "y": y + b.h + 40, "w": min(b.w, 720), "text": b.note, "page": PAGE_ID}
            x += b.w + 80
        y += max(b.h for b in row) + 40 + 300 + 680
    for key, note in EXTRA_NOTES.items():
        notes[key] = {**{k: v for k, v in note.items() if k != "row"}, "y": tops[note["row"]] - 380, "page": PAGE_ID}

    clashes = sorted(k for k in list(notes) + list(boards) if (k in index["notes"] or k in index["boards"]) and not OWN.match(k))
    if clashes:
        raise click.ClickException(f"Already used: {', '.join(clashes)}")
    stale = sorted(k for k in index["boards"] if OWN.match(k) and k not in boards)
    index["boards"] = {k: v for k, v in index["boards"].items() if not OWN.match(k)} | boards
    index["notes"] = {k: v for k, v in index["notes"].items() if not OWN.match(k)} | notes
    index["order"] = [f for f in index["order"] if f in index["boards"]] + [f for f in boards if f not in index["order"]]
    canvas.write_text(json.dumps(index, ensure_ascii=False, indent=2))
    click.echo(f"Merged {len(boards)} boards and {len(notes)} notes into {canvas}, from y {tops[0]}")
    for name in stale:
        click.echo(f"No longer drawn, remove from the canvas: project/{name}")


if __name__ == "__main__":
    main()
