import { clamp, ease, lerp, S, spr } from "../lib/motion";
import { bezier } from "./camera";
import { bar, BEAT } from "./timeline";

// The three grid headlines, one motion from the grid to the caption at the top: where everything is at a time `t`.
// Pure numbers, film T and frame px; titles.tsx draws them, and the checks read them without a browser.
//
// One system for all three: a fine grid of `G` px with a line through the middle of the frame, and rectangles whose
// edges lie on it. The words are the chapter's caption itself: they come up in the rectangles and slide into the
// caption's line, where the shared caption (kit.tsx, `Header`) takes over on the same pixels.
//
// - Stack (6:2 to 7:3): the title leaves and the MacBook falls away, turning; while it falls three stepped rectangles open one
//   after another, each on an accent; the words slide up into one line as the MacBook comes back.
// - Switch (14:2 to 15:3): two rectangles on one line; the selection crosses from the first to the second.
// - Move and resize (break 1, 27:3 to 29:3): one pointer pulls a rectangle open by its corner, goes back to the divider,
//   takes hold of it on the first pickup kick and pulls it back in one go, harder on each of the kicks that follow, home at
//   the left edge on the push. The rectangle then opens at the top, the words lift off on the band's downbeat and
//   are the caption on beat 2, and it widens to the MacBook's own outline.

// ---------------------------------------------------------------- the grid and the type

/** The grid's step (px). Vertical lines at 960 + n G, horizontal ones at n G. */
export const G = 44;
export const gx = (n: number) => 960 + n * G;
export const gy = (n: number) => n * G;

/** The caption's line (kit.tsx `CAPTION`; repeated here so this file needs no React). */
export const LINE = { y: 74, size: 84 };
/** The size "Move and resize / from anywhere." is set at before it becomes the caption. */
export const BIG = 148;

/**
 * Word widths of a sentence at 100 px, and a space's (measured in the browser: titles.tsx `WordMetrics`). `line`: the
 * caption itself as the browser sets it, its width and each word's left edge in it (px at the caption's size).
 */
export type Metrics = { words: number[]; space: number; line?: { width: number; at: number[] } };
/** A word: its left edge, its line's centre, its size (px). `clip`: only what lies in this box is there yet. */
export type Box = { l: number; r: number; t: number; b: number };
export type Word = { i: number; x: number; y: number; size: number; clip?: Box };
/**
 * A rectangle. `blue`: the part of it (from x to x) that is the selection. `fill`: the pale fill's strength. `side`,
 * `end`: how far its horizontal and vertical edges run on past the corners (px). `gap`: the part of its top edge that is
 * open (0 to 1, from the middle). `mid`: a line across it, where two rectangles meet. `points`: the corner points' size
 * (0 to 1). `line`: the outline's strength.
 */
export type Cell = Box & { blue?: [number, number]; fill: number; side: number; end: number; gap?: number; mid?: number; points: number; line: number };
export type Shot = {
  words: Word[];
  cells: Cell[];
  /** The fine grid: how far it has spread from (x, y), 0 to 1. */
  field: { show: number; x: number; y: number };
  /** The square handle on a corner, the round grip on the divider: size 0 to 1, `held` 0 to 1. */
  corner?: { x: number; y: number; show: number };
  grip?: { x: number; y: number; show: number; held: number };
  pointer?: { x: number; y: number; pressed: number; opacity: number };
};

const s = (t: number, a: number, b: number) => ease.smoother(clamp((t - a) / (b - a)));
/** Off gently, home early, a long settle: the MacBook coming back up, and the words with it. */
const HOME = bezier(0.45, 0, 0.3, 1);
const home = (t: number, a: number, b: number) => HOME(clamp((t - a) / (b - a)));

/** Left edges of a sentence's words in the caption's line, centred on the frame: where the caption has them, so it takes over without a pixel moving. */
export function captionX(m: Metrics): number[] {
  if (m.line) return m.line.at.map((x) => 960 - m.line!.width / 2 + x);
  const k = LINE.size / 100;
  let x = 960 - ((m.words.reduce((a, w) => a + w, 0) + (m.words.length - 1) * m.space) * k) / 2;
  return m.words.map((w) => {
    const at = x;
    x += (w + m.space) * k;
    return at;
  });
}
/** A run of words set with normal spaces: its width at `size`. */
export const runWidth = (m: Metrics, run: number[], size: number) => ((run.reduce((a, i) => a + m.words[i], 0) + (run.length - 1) * m.space) * size) / 100;
/** The run's words from its left edge `x`. */
function setRun(m: Metrics, run: number[], x: number, y: number, size: number): Word[] {
  let at = x;
  return run.map((i) => {
    const w = { i, x: at, y, size };
    at += ((m.words[i] + m.space) * size) / 100;
    return w;
  });
}

// ---------------------------------------------------------------- times (film T)

export const STACK_T = {
  /** On 6:2, one of the song's strong hits, everything goes: the title straight up and out, the MacBook down (`dipAt`). */
  start: bar(6, 2),
  /** The fine grid spreads into the place it leaves, and the first rectangle's guides are drawn there as soon as the title is out of their way. */
  field: bar(6, 2) + 3,
  guides: bar(6, 2) + 4.5,
  /** The rectangles open, each of them there on an accent: 6:3.5, 6:4, 6:4.5 (the opening's last tenth is too slow to see). */
  open: bar(6, 3.5) - 9,
  step: BEAT / 2,
  openFor: 10,
  /** They let go of the words, which leave for the caption's line; the MacBook comes back with them. */
  dock: bar(7, 3) - 22.7,
  /** The words are the caption: at rest to the eye on 7:3, as the Stack chapter's first window opens. */
  docked: bar(7, 3) + 3.3,
};
const wt = bar(14, 2);
export const SWITCH_T = {
  /** On the accent 14:2; the pair is open on 14:3.5. */
  start: wt,
  open: bar(14, 3.5) - 12.1,
  openFor: 12,
  /** The selection crosses, and is there on the push into bar 15. */
  sweep: bar(14, 4.5) - 10.9,
  sweepFor: 12.5,
  /** The words are home, 21 T later, on 15:2.5 (it sounds a little ahead of its eighth, 25.450 s). */
  dock: bar(15, 2.5) - 21.5,
  docked: bar(15, 2.5) + 1,
};
export const RESIZE_T = {
  /** The pointer is there, and the first two lines cross under it: the MacBook has sunk clear of the place. */
  start: bar(28) - 1.5,
  pull: bar(28) + 1,
  pulled: bar(28, 2.1),
  /** The pointer takes the divider, on the first kick. */
  press: bar(28, 3),
  /** The four accents of the pull: taken on 28:3, a harder pull on 28:3.5 and on 28:4, home on the push 28:4.5. */
  kicks: [bar(28, 3), bar(28, 3.5), bar(28, 4), bar(28, 4.5)],
  release: bar(28, 4.5),
  /** The top edge opens and, on the downbeat, the words leave. */
  gap: bar(29) - 5,
  flow: bar(29) - 1.8,
  /** The words are the caption, on beat 2 (the settle's last pixel comes a frame later). */
  docked: bar(29, 2) + 1,
  /** The rectangle is the MacBook's outline; the MacBook arrives in it. */
  outline: bar(29) + 17,
  clear: bar(29) + 26,
};

/** How long the caption before a grid headline takes to leave: straight up, out of the frame (no fade). */
export const LEAVE = { for: 9.6, px: 150 };
export const leaving = (t: number, at: number) => LEAVE.px * s(t, at, at + LEAVE.for);

/** How far the MacBook stands below its place (px, frame space: V5.tsx adds it to the camera's `sy`), and how long it takes to get there: it is out of a rectangle's way before the rectangle opens. */
const DIPS = [
  // Down while the first two words are drawn; up on the last words' own clock, so it never catches up with them.
  { px: 528, down: STACK_T.start, downFor: 22, up: STACK_T.dock + 3.4, upFor: 22 },
  { px: 396, down: SWITCH_T.start, downFor: 19, up: SWITCH_T.dock + 1, upFor: 21 },
];
export const dipAt = (t: number) => DIPS.reduce((y, d) => y + d.px * (s(t, d.down, d.down + d.downFor) - home(t, d.up, d.up + d.upFor)), 0);

// ---------------------------------------------------------------- Stack

const STEPS: { from: number; to: number; row: number; run: number[] }[] = [
  { from: -10, to: -3, row: 2, run: [0] },
  { from: -6, to: 3, row: 6, run: [1] },
  { from: -2, to: 11, row: 10, run: [2, 3, 4] },
];
/** A rectangle's height, in steps. */
const TALL = 3;
/** The edges run on past the corners by this much (px). */
const PAST = 112;

/** An opening rectangle's right edge, and a leaving one's left edge, over its last moments: the line that is left shrinks to nothing. */
const nib = (x: number) => clamp(x, 0, 1);

export function stackShot(t: number, m: Metrics): Shot | null {
  const T = STACK_T;
  if (t < T.field || t >= T.docked) return null;
  const cap = captionX(m);
  const words: Word[] = [];
  const cells: Cell[] = [];
  STEPS.forEach(({ from, to, row, run }, j) => {
    const l = gx(from), r = gx(to), top = gy(row), bottom = gy(row + TALL);
    const at = T.open + j * T.step;
    const open = s(t, at, at + T.openFor);
    // (Closed before the words cross its edges, and before the MacBook is back up at it.)
    const go = T.dock - 2 + j * 0.8;
    const close = s(t, go, go + 8);
    // The first one's edge and its guides are there before it opens, and wait for it.
    const drawn = j === 0 ? s(t, T.guides, T.guides + 9) : 0;
    const born = Math.max(drawn, nib((t - at + 2) / 4)), gone = nib((t - go - 7) / 2.5);
    const tall = born * (1 - gone);
    if (born > 0 && gone < 1) {
      const mid = (top + bottom) / 2, half = ((bottom - top) / 2) * tall;
      cells.push({ l: lerp(l, r, close), r: lerp(l, r, open), t: mid - half, b: mid + half, blue: j === 0 ? [l, r] : undefined, fill: 1, side: PAST * Math.max(open, drawn) * (1 - close), end: 0, points: tall, line: 1 });
    }
    if (open > 0) {
      const w = runWidth(m, run, LINE.size);
      const x0 = l + (r - l - w) / 2, y0 = (top + bottom) / 2;
      // Sideways first, then up: a run never passes through the one before it.
      const a = T.dock + 1 + j * 1.2;
      const px = home(t, a, a + 17), py = home(t, a, a + 22);
      setRun(m, run, lerp(x0, cap[run[0]], px), lerp(y0, LINE.y, py), LINE.size).forEach((q) => words.push({ ...q, clip: open < 1 ? { l, r: lerp(l, r, open), t: top, b: bottom } : undefined }));
    }
  });
  return { words, cells, field: { show: s(t, T.field, T.field + 17) * (1 - s(t, T.dock + 6, T.dock + 22)), x: gx(0), y: gy(7) } };
}

// ---------------------------------------------------------------- Switch

const PAIR = { l: gx(-11), mid: gx(0), r: gx(11), row: 4, tall: 4 };

export function switchShot(t: number, m: Metrics): Shot | null {
  const T = SWITCH_T;
  if (t < T.start || t >= T.docked) return null;
  const cap = captionX(m);
  const open = s(t, T.open, T.open + T.openFor);
  // The words and their rectangles go up together, so the letters stay in them until the rectangles have closed.
  const up = home(t, T.dock + 1, T.dock + 21);
  const close = s(t, T.dock, T.dock + 14);
  const y = lerp(gy(PAIR.row + PAIR.tall / 2), LINE.y, up);
  const half = (PAIR.tall * G) / 2;
  const runs = [[0], [1, 2]];
  const side = home(t, T.dock + 1, T.dock + 19);
  // The right edge comes in with the words, so the selection closes on their last letter, not beside it.
  const right = lerp(PAIR.r, cap[2] + (m.words[2] * LINE.size) / 100 + 34, side);
  const edge = lerp(PAIR.l, right, open);
  const words = runs.flatMap((run, j) => {
    const w = runWidth(m, run, LINE.size);
    const x0 = (j ? PAIR.mid + PAIR.r : PAIR.l + PAIR.mid) / 2 - w / 2;
    return setRun(m, run, lerp(x0, cap[run[0]], side), y, LINE.size).map((q) => ({ ...q, clip: open < 1 ? { l: PAIR.l, r: edge, t: y - half, b: y + half } : undefined }));
  });
  // The selection's leading edge sets out first and its trailing edge follows.
  const lead = s(t, T.sweep, T.sweep + T.sweepFor - 1.5), trail = s(t, T.sweep + 1.5, T.sweep + T.sweepFor);
  const born = nib((t - T.open + 2) / 4), gone = nib((t - T.dock - 12.5) / 3);
  const tall = born * (1 - gone);
  // It opens downwards from its top edge, behind the MacBook, which is still on its way out.
  const l = lerp(PAIR.l, right, close);
  const cells: Cell[] =
    born > 0 && gone < 1
      ? [{ l, r: edge, t: y - half * (1 - gone), b: y + half * (2 * born - 1) * (1 - gone), blue: [lerp(PAIR.l, PAIR.mid, trail), lerp(PAIR.mid, right, lead)], fill: 1, side: PAST * open * (1 - close), end: 60 * open * (1 - close), mid: PAIR.mid, points: tall, line: 1 }]
      : [];
  return { words: open > 0 ? words : [], cells, field: { show: s(t, T.start + 2, T.start + 18) * (1 - s(t, T.dock + 6, T.dock + 20)), x: gx(0), y: gy(PAIR.row + PAIR.tall / 2) } };
}
// ---------------------------------------------------------------- Move and resize

/** The rectangle once it is open, and where its corner starts. */
const BOX = { l: gx(-14), r: gx(14), t: gy(7), b: gy(16) };
const SEED = { x: gx(-7), y: gy(9) };
/** The two lines meet at the gap between their words: "Move | and resize" over "from | anywhere.". */
const RUNS = [[0, 1, 2], [3, 4]];

/**
 * How far the divider is on its way (0 to 1): one pull from the press to the release that never stops. Under it runs an even hand
 * that takes `GET_GOING` T to get going and `STOP` T to stop; on the second and the third kick the hand pulls harder, for `SWELL` T
 * each time, at its fastest on the kick; a last pull brings it home on the push. (Its speed between the kicks is half its mean and more.)
 */
const GET_GOING = 2.2, STOP = 1.4, SWELL = 5.6;
const HARDER = 0.17, LAST = 0.12;
export function dividerAt(t: number): number {
  const [from, second, third, to] = RESIZE_T.kicks;
  const even = (x: number) => {
    const n = clamp(x, 0, to - from), all = to - from - (GET_GOING + STOP) / 2, end = to - from - n;
    return (n < GET_GOING ? (n * n) / (2 * GET_GOING) : end < STOP ? all - (end * end) / (2 * STOP) : n - GET_GOING / 2) / all;
  };
  const swell = (a: number, b: number) => { const u = clamp((t - a) / (b - a)); return u * u * (3 - 2 * u); };
  return (1 - 2 * HARDER - LAST) * even(t - from) + HARDER * (swell(second - SWELL / 2, second + SWELL / 2) + swell(third - SWELL / 2, third + SWELL / 2)) + LAST * swell(to - 4.4, to);
}

/** `lid`: the MacBook's outline at rest (frame px), which the rectangle becomes. */
export function resizeShot(t: number, m: Metrics, lid: { l: number; r: number; t: number }): Shot | null {
  const T = RESIZE_T;
  if (t < T.start || t >= T.clear) return null;
  const cap = captionX(m);
  const k = BIG / 100;
  // The type block: the second column starts at the same x in both lines.
  const col1 = m.words[0] * k, gap = m.space * k, col2 = Math.max(runWidth(m, [1, 2], BIG), m.words[4] * k);
  const x0 = 960 - (col1 + gap + col2) / 2;
  const x1 = x0 + col1 + gap - (m.words[3] * k + gap);
  const mid = (BOX.t + BOX.b) / 2, lead = BIG * 0.6;
  const rows = [mid - lead - 4, mid + lead - 4];
  /** The divider waits on a line of the fine grid, in the last word of both lines. */
  const div0 = gx(8);

  const pull = s(t, T.pull, T.pulled), down = s(t, T.pull + 0.6, T.pulled - 3.4);
  const corner = { x: lerp(SEED.x, BOX.r, pull), y: lerp(SEED.y, BOX.b, down) + 18 * Math.sin(Math.PI * pull) };
  const div = lerp(div0, BOX.l, dividerAt(t));
  const wide = home(t, T.flow, T.outline);
  const l = lerp(lerp(SEED.x, BOX.l, pull), lid.l, wide);
  const r = lerp(corner.x, lid.r, wide);
  const top = lerp(lerp(SEED.y, BOX.t, down), lid.t, wide);
  const bottom = lerp(corner.y, 1180, wide);

  const born = s(t, T.start, T.start + 4);
  const cross = 34 * born * (1 - pull);
  const out = s(t, T.outline - 1, T.clear);
  const cell: Cell = {
    l, r, t: top, b: bottom,
    // (Gone for good once the divider has reached the edge: the rectangle opens further to the left than that.)
    blue: t < T.release ? [l, Math.min(div, r)] : undefined,
    fill: 1 - s(t, T.flow - 1, T.flow + 17),
    side: cross + 1200 * pull * (1 - s(t, T.flow - 1, T.flow + 14)),
    end: cross + 700 * pull * (1 - s(t, T.flow - 1, T.flow + 14)),
    // (Not quite to the corners: two short pieces stay, and are the MacBook's upper corners when it arrives.)
    gap: 0.93 * s(t, T.gap, T.gap + 6.5),
    points: born * (1 - out),
    line: born * (1 - out),
  };

  // The words: up into place one after another as the rectangle uncovers them; then each line, rigid, becomes its half of
  // the caption. The size goes first, then the second line slides out beside the first, and last it comes up into the row
  // (the shares of the move were searched for: no two words nearer than 14 px, none across the rectangle's side).
  const rise = [7.2, 9.4, 9.4, 15.4, 17.4].map((at) => spr(t, T.start + at, { w: 15, z: 0.72 }));
  const D = T.docked - T.flow;
  const leg = (from: number, to: number) => home(t, T.flow + from * D, T.flow + to * D);
  const size = BIG * (LINE.size / BIG) ** leg(0, 0.74);
  const up = leg(0, 0.8);
  const words = [
    ...setRun(m, RUNS[0], lerp(x0, cap[0], up), lerp(rows[0], LINE.y, up), size),
    ...setRun(m, RUNS[1], lerp(x1, cap[3], leg(0.02, 0.66)), lerp(rows[1], LINE.y, leg(0.1, 1)), size),
  ].map((q) => ({ ...q, y: q.y + 44 * (1 - rise[q.i]), clip: t < T.gap ? { l, r, t: top, b: bottom } : undefined }));

  // One pointer: with the corner, then on an arc back to the divider, then with the divider, then off to the left.
  const back = s(t, T.pulled - 0.5, T.press - 0.4);
  const gripY = mid + 26;
  const off = s(t, T.release + 1, T.release + 12);
  const held = clamp((t - T.press + 0.3) / 1.4) * (1 - clamp((t - T.release) / 1.8));
  const pointer = {
    x: t < T.press ? lerp(corner.x, div0, back) : div - 150 * off,
    y: t < T.press ? lerp(corner.y, gripY, back) + 58 * Math.sin(Math.PI * back) : gripY + 78 * off,
    pressed: Math.max(held, clamp((t - T.pull + 1) / 1.4) * (1 - clamp((t - T.pulled) / 1.8))),
    opacity: s(t, T.start, T.start + 3) * (1 - s(t, T.release + 3, T.release + 12)),
  };
  return {
    // (From `docked` on the caption itself draws them; the outline is still on its way out.)
    words: t < T.docked ? words : [],
    cells: [cell],
    field: { show: s(t, T.start + 1, T.pulled - 2) * (1 - s(t, T.flow + 12, T.outline + 6)), x: 960, y: mid },
    corner: { x: corner.x, y: corner.y, show: born * (1 - s(t, T.pulled + 0.5, T.pulled + 5)) },
    grip: { x: div, y: gripY, show: spr(t, T.pulled - 3, S.ui) * (1 - s(t, T.release + 1.5, T.release + 7)), held },
    pointer,
  };
}
