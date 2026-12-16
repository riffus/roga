"""The files the Changes boards show: whole files, before and after, so that the
hunks, the line numbers, the counts and the unmodified lines between hunks are
all worked out rather than typed in."""

from __future__ import annotations

import difflib
import re
from dataclasses import dataclass, field

CONTEXT = 3
SMALLEST_GAP = 4      # fewer unmodified lines than this just show

BACKOFF_OLD = '''\
import { MINUTE, SECOND } from "../core";

/** How long to wait after a failure: twice as long each time, up to ten minutes. */
export function backoff(attempt: number): number {
  return Math.min(SECOND * 2 ** attempt, 10 * MINUTE);
}
'''
BACKOFF_NEW = '''\
import { MINUTE, SECOND } from "../core";

/** A feed that fails this often in a row is stale. */
export const MAX_ATTEMPTS = 5;

/** How long to wait after a failure: twice as long each time, up to ten minutes. */
export function backoff(attempt: number): number {
  return Math.min(SECOND * 2 ** (attempt - 1), 10 * MINUTE);
}
'''

INGEST_OLD = '''\
import { HOUR } from "../core";
import { log } from "../log";
import { store } from "../store";
import * as retry from "./backoff";
import { parse, Report } from "./parse";
import { Feed } from "./types";

const TIMEOUT = 20_000;

/** The feed's raw text, or an error after 20 seconds. */
async function fetchFeed(url: string): Promise<string> {
  const response = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT) });
  if (!response.ok) throw new Error(`${response.status} from ${url}`);
  return response.text();
}

const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));

/** Reads one feed, and waits longer after each failure. */
export async function ingest(feed: Feed) {
  const started = Date.now();

  for (let attempt = 1; ; attempt++) {
    try {
      return parse(await fetchFeed(feed.url));
    } catch (error) {
      log.warn("feed failed", feed.id, error);
      await sleep(retry.backoff(attempt));
    }
  }
}

/** Feeds whose next poll has come, the longest overdue first. */
function due(feeds: Feed[]): Feed[] {
  return feeds
    .filter((feed) => feed.nextPoll <= Date.now())
    .sort((a, b) => a.nextPoll - b.nextPoll);
}

export function schedule(feed: Feed, report: Report) {
  feed.nextPoll = Date.now() + feed.interval;
  feed.lastReport = report.at;
}

export async function pollFeeds(feeds: Feed[]) {
  for (const feed of due(feeds)) {
    const report = await ingest(feed);
    if (!report) continue;
    await store.write(feed.id, report);
    schedule(feed, report);
  }
}
'''
INGEST_NEW = '''\
import { HOUR } from "../core";
import { log } from "../log";
import { store } from "../store";
import * as retry from "./backoff";
import { parse, Report } from "./parse";
import { Feed } from "./types";

const TIMEOUT = 20_000;

/** The feed's raw text, or an error after 20 seconds. */
async function fetchFeed(url: string): Promise<string> {
  const response = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT) });
  if (!response.ok) throw new Error(`${response.status} from ${url}`);
  return response.text();
}

const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));

/** Reads one feed, and waits longer after each failure. */
export async function ingest(feed: Feed) {
  const started = Date.now();

  for (let attempt = 1; attempt <= retry.MAX_ATTEMPTS; attempt++) {
    try {
      return parse(await fetchFeed(feed.url));
    } catch (error) {
      log.warn("feed failed", { id: feed.id, attempt, error });
      await sleep(retry.backoff(attempt));
    }
  }

  // Give the slot back, and let the status page say so.
  await store.patch(feed.id, { stale: true, staleSince: started });
  return null;
}

/** Feeds whose next poll has come, the longest overdue first. */
function due(feeds: Feed[]): Feed[] {
  return feeds
    .filter((feed) => feed.nextPoll <= Date.now())
    .sort((a, b) => a.nextPoll - b.nextPoll);
}

export function schedule(feed: Feed, report: Report) {
  feed.nextPoll = Date.now() + feed.interval;
  feed.lastReport = report.at;
}

export async function pollFeeds(feeds: Feed[]) {
  for (const feed of due(feeds)) {
    const report = await ingest(feed);
    if (!report) continue;
    await store.write(feed.id, report);
    schedule(feed, report);
  }
}
'''

STALE_NEW = '''\
import { store } from "../store";
import { Feed } from "../feeds/types";

/** The feeds the status page lists as stale, the longest first. */
export async function staleFeeds(): Promise<Feed[]> {
  const feeds = await store.where<Feed>({ stale: true });
  return feeds.sort((a, b) => a.staleSince - b.staleSince);
}

/** A feed that answers again goes back to its usual schedule. */
export async function markFresh(feed: Feed) {
  if (!feed.stale) return;
  await store.patch(feed.id, { stale: false, staleSince: null });
}
'''

TEST_OLD = '''\
import { describe, expect, it, vi } from "vitest";
import { ingest, pollFeeds } from "../src/feeds/ingest";
import { failingFeed, sleep, waits } from "./fixtures";

vi.mock("../src/log");

describe("ingest", () => {
  it("returns the report from the first answer", async () => {
    const feed = failingFeed({ times: 0 });
    expect((await ingest(feed)).station).toBe("kodiak");
  });

  it("gives up on a request after 20 seconds", async () => {
    const feed = failingFeed({ times: 1, hangs: true });
    await ingest(feed);
    expect(feed.requests[0].aborted).toBe(true);
  });

  it("retries with a longer wait each time", async () => {
    const feed = failingFeed({ times: 2 });
    await ingest(feed);
    expect(sleep).toHaveBeenCalledTimes(2);
  });
});

describe("pollFeeds", () => {
  it("reads the longest overdue feed first", async () => {
    const feeds = [failingFeed({ due: -5 }), failingFeed({ due: -60 })];
    await pollFeeds(feeds);
    expect(feeds[1].readAt).toBeLessThan(feeds[0].readAt);
  });

  it("goes on when one feed has nothing new", async () => {
    const feeds = [failingFeed({ empty: true }), failingFeed({ times: 0 })];
    await pollFeeds(feeds);
    expect(feeds[1].lastReport).toBeDefined();
  });
});
'''
TEST_NEW = '''\
import { describe, expect, it, vi } from "vitest";
import { ingest, pollFeeds } from "../src/feeds/ingest";
import { failingFeed, sleep, waits } from "./fixtures";

vi.mock("../src/log");

describe("ingest", () => {
  it("returns the report from the first answer", async () => {
    const feed = failingFeed({ times: 0 });
    expect((await ingest(feed)).station).toBe("kodiak");
  });

  it("gives up on a request after 20 seconds", async () => {
    const feed = failingFeed({ times: 1, hangs: true });
    await ingest(feed);
    expect(feed.requests[0].aborted).toBe(true);
  });

  it("retries with a longer wait each time", async () => {
    const feed = failingFeed({ times: 2 });
    expect(await ingest(feed)).not.toBeNull();
    expect(waits()).toEqual([1_000, 2_000]);
  });

  it("gives up after five failures", async () => {
    const feed = failingFeed({ times: 5 });
    expect(await ingest(feed)).toBeNull();
    expect(feed.stale).toBe(true);
  });
});

describe("pollFeeds", () => {
  it("reads the longest overdue feed first", async () => {
    const feeds = [failingFeed({ due: -5 }), failingFeed({ due: -60 })];
    await pollFeeds(feeds);
    expect(feeds[1].readAt).toBeLessThan(feeds[0].readAt);
  });

  it("goes on when one feed has nothing new", async () => {
    const feeds = [failingFeed({ empty: true }), failingFeed({ times: 0 })];
    await pollFeeds(feeds);
    expect(feeds[1].lastReport).toBeDefined();
  });

  it("leaves a stale feed alone", async () => {
    const feed = failingFeed({ times: 5 });
    await pollFeeds([feed, feed]);
    expect(feed.requests).toHaveLength(5);
  });
});
'''

ERRORS_NEW = '''\
import { Station } from "../stations/types";

/** Thrown when a station's harmonics give no high water in a day. */
export class TideLookupError extends Error {
  constructor(id: Station["id"], from: Date) {
    super(`No high water for ${id} after ${from.toISOString()}`);
  }
}
'''
TIDES_OLD = '''\
import { Station, TideEvent } from "../stations/types";
import { DAY, HOUR } from "../core";
import { harmonicsFor, heightAt, predictEvents } from "./harmonics";

export function nextHighWater(station: Station, from: Date) {
  const offsetHours = station.longitude / 15;
  const local = new Date(from.getTime() + offsetHours * HOUR);
  const events = predictEvents(harmonicsFor(station), local, DAY);
  return events.find((event) => event.kind === "high");
}

/** How far the water moves between two events, in meters. */
export function range(a: TideEvent, b: TideEvent): number {
  return Math.abs(a.height - b.height);
}

/** Springs are within two days of a new or a full moon. */
export function isSpring(event: TideEvent): boolean {
  return event.moonAge < 2 || Math.abs(event.moonAge - 14.8) < 2;
}

export function tideTable(station: Station, day: Date) {
  const harmonics = harmonicsFor(station);
  const rows = [];
  for (const event of predictEvents(harmonics, day, DAY)) {
    rows.push({ at: event.at, height: event.height });
  }
  return rows;
}
'''
TIDES_NEW = '''\
import { Station, TideEvent } from "../stations/types";
import { DAY, HOUR } from "../core";
import { harmonicsFor, heightAt, predictEvents } from "./harmonics";
import { TideLookupError } from "./errors";

function normalizeLongitude(longitude: number): number {
  const wrapped = ((longitude + 180) % 360) - 180;
  return wrapped < -180 ? wrapped + 360 : wrapped;
}

export function nextHighWater(station: Station, from: Date) {
  const offsetHours = normalizeLongitude(station.longitude) / 15;
  const local = new Date(from.getTime() + offsetHours * HOUR);
  const events = predictEvents(harmonicsFor(station), local, DAY);
  const high = events.find((event) => event.kind === "high");
  if (!high) throw new TideLookupError(station.id, from);
  return high;
}

/** How far the water moves between two events, in meters. */
export function range(a: TideEvent, b: TideEvent): number {
  return Math.abs(a.height - b.height);
}

/** Springs are within two days of a new or a full moon. */
export function isSpring(event: TideEvent): boolean {
  return event.moonAge < 2 || Math.abs(event.moonAge - 14.8) < 2;
}

export function tideTable(station: Station, day: Date) {
  const harmonics = harmonicsFor(station);
  const rows = [];
  for (const event of predictEvents(harmonics, day, DAY)) {
    const height = heightAt(harmonics, event.at);
    rows.push({ at: event.at, height });
  }
  return rows;
}
'''
FORECAST_TEST_OLD = '''\
import { describe, expect, it } from "vitest";
import { nextHighWater } from "../src/forecast/tides";
import { apia, kodiak } from "./fixtures";

describe("nextHighWater", () => {
  it("finds the next high water", () => {
    const high = nextHighWater(kodiak, new Date("2026-11-27T06:00Z"));
    expect(high.at).toEqual(new Date("2026-11-27T11:42Z"));
  });
});
'''
FORECAST_TEST_NEW = '''\
import { describe, expect, it } from "vitest";
import { nextHighWater } from "../src/forecast/tides";
import { apia, kodiak } from "./fixtures";

describe("nextHighWater", () => {
  it("finds the next high water", () => {
    const high = nextHighWater(kodiak, new Date("2026-11-27T06:00Z"));
    expect(high.at).toEqual(new Date("2026-11-27T11:42Z"));
  });

  it("works across the date line", () => {
    const high = nextHighWater(apia, new Date("2026-11-27T06:00Z"));
    expect(high.at).toEqual(new Date("2026-11-27T09:18Z"));
  });
});
'''


@dataclass
class Line:
    kind: str                       # " ", "+" or "-"
    old: int | None
    new: int | None
    text: str
    words: list[tuple[int, int]] = field(default_factory=list)


@dataclass
class Gap:
    lines: list[Line]
    place: str                      # "top", "middle" or "end"
    context: str = ""


@dataclass
class Hunk:
    lines: list[Line]
    index: int = 0

    @property
    def plus(self) -> int:
        return sum(l.kind == "+" for l in self.lines)

    @property
    def minus(self) -> int:
        return sum(l.kind == "-" for l in self.lines)

    @property
    def span(self) -> str:
        new = [l.new for l in self.lines if l.new]
        return f"{new[0]}–{new[-1]}"


@dataclass
class File:
    key: str
    letter: str
    folder: str
    name: str
    old: str
    new: str

    def __post_init__(self) -> None:
        self.lines = _lines(self.old.splitlines(), self.new.splitlines())
        self.parts = _parts(self.lines)
        self.plus = sum(l.kind == "+" for l in self.lines)
        self.minus = sum(l.kind == "-" for l in self.lines)

    @property
    def hunks(self) -> list[Hunk]:
        return [p for p in self.parts if isinstance(p, Hunk)]


_TOKEN = re.compile(r"\w+|\s+|[^\w\s]")


def _words(a: str, b: str) -> tuple[list[tuple[int, int]], list[tuple[int, int]]]:
    """What changed between two lines, as ranges of characters, or nothing when
    most of the line did."""
    ta, tb = _TOKEN.findall(a), _TOKEN.findall(b)
    match = difflib.SequenceMatcher(None, ta, tb, autojunk=False)
    if match.ratio() < 0.45:
        return [], []

    def ranges(tokens: list[str], spans: list[tuple[int, int]]) -> list[tuple[int, int]]:
        at = [0]
        for t in tokens:
            at.append(at[-1] + len(t))
        out: list[tuple[int, int]] = []
        for i, j in spans:
            if i == j:
                continue
            s, e = at[i], at[j]
            if out and s - out[-1][1] <= 2:
                out[-1] = (out[-1][0], e)
            else:
                out.append((s, e))
        return out
    ops = [o for o in match.get_opcodes() if o[0] != "equal"]
    return ranges(ta, [(o[1], o[2]) for o in ops]), ranges(tb, [(o[3], o[4]) for o in ops])


def _lines(a: list[str], b: list[str]) -> list[Line]:
    out: list[Line] = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag == "equal":
            out += [Line(" ", i + 1, j1 + (i - i1) + 1, a[i]) for i in range(i1, i2)]
            continue
        gone = [Line("-", i + 1, None, a[i]) for i in range(i1, i2)]
        came = [Line("+", None, j + 1, b[j]) for j in range(j1, j2)]
        for g, c in zip(gone, came):
            g.words, c.words = _words(g.text, c.text)
        out += gone + came
    return out


def _parts(lines: list[Line]) -> list[Gap | Hunk]:
    keep = set()
    for i, l in enumerate(lines):
        if l.kind != " ":
            keep.update(range(max(0, i - CONTEXT), min(len(lines), i + CONTEXT + 1)))
    i = 0
    while i < len(lines):
        j = i
        while j < len(lines) and (j in keep) == (i in keep):
            j += 1
        if i not in keep and j - i < SMALLEST_GAP:
            keep.update(range(i, j))
            j = i = 0 if i == 0 else i - 1
            continue
        i = j
    parts: list[Gap | Hunk] = []
    i = hunk = 0
    while i < len(lines):
        j = i
        while j < len(lines) and (j in keep) == (i in keep):
            j += 1
        if i in keep:
            parts.append(Hunk(lines[i:j], hunk))
            hunk += 1
        else:
            context = ""
            head = re.compile(r"(export |async |function |class |describe)")
            # The hunk may start with the line that names it.
            if j < len(lines) and not any(head.match(l.text) for l in lines[j:j + CONTEXT]):
                heads = [l.text for l in lines[:j] if head.match(l.text)]
                context = heads[-1] if heads else ""
            place = "top" if i == 0 else "end" if j == len(lines) else "middle"
            parts.append(Gap(lines[i:j], place, context))
        i = j
    return parts


FEED = [
    File("backoff", "M", "src/feeds", "backoff.ts", BACKOFF_OLD, BACKOFF_NEW),
    File("ingest", "M", "src/feeds", "ingest.ts", INGEST_OLD, INGEST_NEW),
    File("stale", "A", "src/status", "stale.ts", "", STALE_NEW),
    File("itest", "M", "tests", "ingest.test.ts", TEST_OLD, TEST_NEW),
]
TIDES = [
    File("errors", "A", "src/forecast", "errors.ts", "", ERRORS_NEW),
    File("tides", "M", "src/forecast", "tides.ts", TIDES_OLD, TIDES_NEW),
    File("ftest", "M", "tests", "forecast.test.ts", FORECAST_TEST_OLD, FORECAST_TEST_NEW),
]


def totals(files: list[File]) -> tuple[int, int]:
    return sum(f.plus for f in files), sum(f.minus for f in files)
