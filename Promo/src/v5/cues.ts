import { fieldRect } from "../explore/real/apps/assistant";
import { stackFrame } from "../lib/layout";
import { clamp, spr } from "../lib/motion";
import { project } from "./blur";
import { CK } from "./card";
import { DK, MOVE as ROOM_MOVE, ROOM, roomAt } from "./displays";
import { E, swapAt } from "./end";
import { ANSWERS, filesPointer, FK, flownAt } from "./files";
import { gx, G, LEAVE, leaving, RESIZE_T, resizeShot, STACK_T, stackShot, SWITCH_T, switchShot, type Metrics, type Shot } from "./grid";
import { apply, rectToQuad } from "./homography";
import { MK, MOVE_HINTS, movePointer } from "./move";
import { FLIGHT_UP, HAND, OK, PILE, pileFlight, pushSpeed, QUESTION_AT, TITLE_AT } from "./open";
import { filmQuad } from "./plates";
import { HK, LAND_HITS, RL, RU, SHAPE_CAPTION, shapePointer } from "./shape";
import { SK, STACK_LINE, STACK_POINTER } from "./stack";
import { deckAt, WK } from "./switch";
import { FRAME } from "./time";
import { bar } from "./timeline";
import { TK, tipAt, TOUCH_CAPTION, TOUCH_DRAG } from "./touch";
import { viewAt } from "./V5";

// What is heard in the film, when, and where in the frame. The music carries it. A sound is short and dry and says once that something
// has happened; everything one touches, and everything that arrives, has one. Contacts are in front, movement through the air stays
// low and behind them. So:
//
// - a click, a key, a fingertip: always, never the same recording twice running;
// - what is taken in the hand, and what seats in a zone: a small pick-up, and a knock with a catch in it, heavier for a heavier thing;
// - the headlines: their rectangles, words and arrival, the first and the last strongest; the same for the title and, word by word, the end card;
// - a window that comes forward by a key or a click in the pill: the edge of a card;
// - what is on its way over a distance (carried windows, a layout, the headlines, the fan, the big camera moves): low air, quiet, and it gives way
//   to every contact. Nothing of it is light or hissing;
// - a new layout is one event: a low push as its windows set out, their knocks across the picture as they stand, the last the deepest;
// - silent: a pill that opens under the pointer, hint chips, small camera moves.
//
// Each sound answers one thing that happens in the picture (`why`). Times and places are read from the picture's own constants, so a
// sound moves with what it belongs to. How each one is made, and the mix, are outside the project.
//
// - A hit is one event: `s` is the sound, `x` where it is in the frame (0 to 1920, for the stereo place), `g` dB on top of the level
//   its kind has.
// - A gesture is a movement with a length. Its sound is made from the movement's own speed and place, so it starts, is loudest and
//   ends with it.

export type Hit = { t: number; s: string; x: number; g?: number; why: string };
export type Gesture = {
  kind: "carry" | "sweep" | "push" | "glide" | "slide" | "zip" | "stretch" | "rise" | "pull" | "climb";
  from: number;
  to: number;
  /** Speed (px per second in the frame; `zip`: grid lines crossed; `stretch`, `pull`: share of the way, 0 to 1) and place at film time t. */
  at: (t: number) => { v: number; x: number };
  g?: number;
  why: string;
};
type Part = { hits: Hit[]; gestures?: Gesture[] };

/** The first output frame that shows a change at t. */
const seen = (t: number) => Math.ceil(t / FRAME - 1e-6) * FRAME;
/** Where a desk point is in the frame. */
const px = (t: number, x: number, y: number) => clamp(project(viewAt(t), x, y).x, 0, 1920);
/** Where a point (u, v: 0 to 1) of a device's screen is in the frame of the last shot. */
const onDevice = (id: "studio" | "macbook", t: number, u: number, v: number) => {
  const { f, placement } = roomAt(t, viewAt(t));
  return apply(rectToQuad(1, 1, filmQuad(ROOM_MOVE, id, f, placement)), u, v)[0];
};
/** The first time in [from, to] at which `done` holds. */
const when = (from: number, to: number, done: (t: number) => boolean) => {
  for (let t = from; t < to; t += 0.05) if (done(t)) return t;
  return to;
};
/** The air behind a hand that carries something: its speed and its place in the frame (the desk point it holds). */
const carry = (hand: (t: number) => { x: number; y: number }, from: number, to: number, why: string, g = 0): Gesture => ({
  kind: "carry", from, to, g, why,
  at: (t) => {
    const p = (k: number) => { const q = hand(clamp(k, from, to)); return project(viewAt(k), q.x, q.y); };
    const a = p(t - 0.25), b = p(t + 0.25);
    return { v: (Math.hypot(b.x - a.x, b.y - a.y) / 0.5) * 30, x: clamp((a.x + b.x) / 2, 0, 1920) };
  },
});
/** A caption stands, to the eye, this long after it starts to rise (kit.tsx, `Header`). */
const STANDS = 7;

// ---------------------------------------------------------------- the camera

/** The camera's move in the frame: the fastest of a grid of points, and which way the picture goes (its middle's own x speed). */
export const cameraAt = (t: number): { v: number; dx: number } => {
  const h = 0.25;
  if (t < HAND.to) return { v: pushSpeed(t, viewAt(t)) * 30, dx: 0 };
  if (t >= DK.pull - 10) {
    const mid = (k: number) => (onDevice("studio", k, 0.5, 0.5) + onDevice("macbook", k, 0.5, 0.5)) / 2;
    // The MacBook is in the frame all the way, so its corners give one unbroken speed (the monitor comes in from outside).
    const lid = (k: number) => { const { f, placement } = roomAt(k, viewAt(k)); return filmQuad(ROOM_MOVE, "macbook", f, placement); };
    const a = lid(t - h), b = lid(t + h);
    const v = a.reduce((s, [x, y], i) => s + Math.hypot(b[i][0] - x, b[i][1] - y), 0) / 4 / (2 * h);
    return { v: v * 30 * 2.7, dx: ((mid(t + h) - mid(t - h)) / (2 * h)) * 30 };
  }
  const a = viewAt(t - h), b = viewAt(t + h);
  let v = 0;
  for (const [x, y] of [[0, 0], [720, 0], [1440, 0], [0, 473], [1440, 473], [0, 946], [720, 946], [1440, 946]]) {
    const p = project(a, x, y), q = project(b, x, y);
    v = Math.max(v, Math.hypot(q.x - p.x, q.y - p.y));
  }
  return { v: (v / (2 * h)) * 30, dx: ((project(b, 720, 473).x - project(a, 720, 473).x) / (2 * h)) * 30 };
};

/**
 * The camera moves one hears: the MacBook that falls away before each of the three headlines and comes back under it, the way out to the split,
 * out to both displays, and on to the end card; quietly, the way back in to the pill when the free window has been closed. `g`: dB beside the usual level; `gust`: how much of a recorded whoosh, slowed, lies in it.
 */
export const AIR: { from: number; to: number; g: number; gust?: number; why: string }[] = [
  { from: TITLE_AT.out - 2, to: TITLE_AT.out + 26, g: -3, why: "the MacBook falls away under the title" },
  { from: STACK_T.dock + 1, to: bar(7, 3) + 1, g: 0, gust: 0.25, why: "the MacBook comes back up under \"Stack windows from any app\"" },
  { from: SK.freeClose + 2, to: SK.pick2 - 3, g: -4, why: "the window is gone, and the camera goes back in on the pill" },
  { from: SWITCH_T.start - 6, to: SWITCH_T.start + 17, g: -4, why: "the MacBook falls away before \"Switch in place\"" },
  { from: SWITCH_T.dock, to: SWITCH_T.docked + 14, g: 0.5, gust: 0.3, why: "it comes back up, and the camera goes in on the tabs" },
  { from: HK.split - 11, to: HK.seated - 1, g: 0.3, why: "the camera draws back for the split" },
  { from: CK.lift, to: bar(28, 1), g: -4.6, why: "the camera lifts off the MacBook, into the silence" },
  { from: CK.back, to: CK.home, g: 3, gust: 0.35, why: "the MacBook comes back up under \"Move and resize from anywhere\"" },
  { from: DK.pull - 4, to: DK.wide, g: 4.5, gust: 0.5, why: "the camera draws back to both displays" },
  { from: ROOM.away, to: ROOM.awayEnd, g: 1.5, gust: 0.4, why: "the camera goes on to the end card" },
];

// ---------------------------------------------------------------- the opening

function opening(): Part {
  const hits: Hit[] = [];
  // The windows open on the MacBook's screen while it still grows in the frame: the first ones clear, those under the question's words
  // held back, the last ones clear again.
  const half = (t: number) => 230 + 480 * clamp(t / 118) ** 1.6;
  const LOUD = [0, -1, -1, -2, -6, -3.5, -2, 0];
  PILE.filter((w) => w.at >= 0).forEach((w, i) => hits.push({ t: seen(w.at + 1.8), s: `open${[0, 1, 7, 3, 5, 6, 4, 2][i]}`, x: 960 + half(w.at) * ((w.rect.x + w.rect.w / 2 - 720) / 720), g: LOUD[i], why: `the ${w.kind} window opens on the pile` }));
  "Where did that window go?".split(" ").forEach((w, i) => hits.push({ t: QUESTION_AT.in + i * 2.6 + 1.6, s: `say${i}`, x: [530, 745, 905, 1130, 1390][i], g: [1, -4, -4, -3, 1.5][i], why: `the question's word "${w}"` }));
  hits.push({ t: OK.launch + 1.2, s: "lift", x: 960, g: 0, why: "the windows are thrown up off the screen, on the crash" });
  hits.push({ t: OK.land, s: "land", x: 960, why: "all of them land as two stacks, on the push, and the MacBook takes the blow" });
  // The title, dry and with no note: a touch, a seat, a knock, one on each of its three accents.
  hits.push({ t: TITLE_AT.words, s: "say2", x: 660, g: -1, why: "\"This is\" stands" });
  hits.push({ t: TITLE_AT.icon, s: "seat", x: 826, g: -3, why: "the icon is set down" });
  hits.push({ t: TITLE_AT.set, s: "name", x: 1180, g: 1, why: "\"Multisway\" is out from behind it" });
  hits.push({ t: bar(6), s: "seat", x: 960, g: -3.5, why: "the title is the heading over the MacBook" });
  return {
    hits,
    gestures: [
      { kind: "pull", from: OK.gather, to: OK.land, at: (t) => ({ v: pileFlight(0, t), x: 960 }), why: "the windows fall back to the screen, faster and faster" },
      { kind: "rise", from: TITLE_AT.up, to: TITLE_AT.up + 14, at: (t) => ({ v: ((spr(t + 0.25, TITLE_AT.up, FLIGHT_UP) - spr(t - 0.25, TITLE_AT.up, FLIGHT_UP)) / 0.5) * 30 * 426, x: 960 }), g: -0.5, why: "the title springs up into the heading's place" },
      { kind: "rise", from: TITLE_AT.out, to: TITLE_AT.out + LEAVE.for, at: (t) => ({ v: ((leaving(t + 0.25, TITLE_AT.out) - leaving(t - 0.25, TITLE_AT.out)) / 0.5) * 30, x: 960 }), g: -3.5, why: "it leaves upward, and the MacBook falls away" },
    ],
  };
}

// ---------------------------------------------------------------- the three grid headlines

/** Word widths at 100 px close enough for a sound's place and moment (the browser measures the real ones: titles.tsx). */
const STACK_M: Metrics = { words: [252, 388, 206, 170, 168], space: 21 };
const SWITCH_M: Metrics = { words: [310, 78, 234], space: 21 };
const MOVE_M: Metrics = { words: ["Move", "and", "resize", "from", "anywhere"].map((w) => w.length * 53), space: 24 };
const LID = { l: 330, r: 1590, t: 150 };
type Shots = (t: number) => Shot | null;
/** The moment each word of a headline is uncovered: its middle passes the opening rectangle's edge. */
function uncovered(shot: Shots, from: number, to: number, m: Metrics) {
  return m.words.map((width, i) => {
    const mid = (w: { x: number; size: number }) => w.x + (width * w.size) / 200;
    const t = when(from, to, (k) => {
      const w = shot(k)?.words.find((q) => q.i === i);
      return !!w && (!w.clip || w.clip.r > mid(w));
    });
    const w = shot(t)?.words.find((q) => q.i === i);
    return { i, t, x: w ? mid(w) : 960 };
  });
}
/** The moment a headline is the caption, to the eye: its last word has 7 % of its way left (the rest is a long, slow settle). */
const home = (shot: Shots, from: number, docked: number) => {
  const end = shot(docked - 0.05)?.words ?? [];
  const far = (t: number) => Math.max(...(shot(t)?.words ?? []).map((w) => { const e = end.find((q) => q.i === w.i); return e ? Math.hypot(e.x - w.x, e.y - w.y) : 0; }));
  const all = far(from + 0.05);
  return when(from + 1, docked, (t) => far(t) < 0.07 * all);
};
/** Grid lines an edge has crossed, as a running number: the zip's ticks fall on its whole values. */
const crossed = (edge: (t: number) => number, t0: number) => (t: number) => ({ v: Math.abs(edge(t) - edge(t0)) / G, x: clamp(edge(t), 0, 1920) });
/** How fast a headline's words move (their mean speed). */
const wordsMove = (shot: Shots) => (t: number) => {
  const a = shot(t - 0.25)?.words ?? [], b = shot(t + 0.25)?.words ?? [];
  const both = a.flatMap((p) => { const q = b.find((k) => k.i === p.i); return q ? [Math.hypot(q.x - p.x, q.y - p.y)] : []; });
  return { v: both.length ? (both.reduce((s, d) => s + d, 0) / both.length / 0.5) * 30 : 0, x: 960 };
};
/** An opening rectangle is there, to the eye, after this share of its time. */
const THERE = 0.88;

function headlines(): Part {
  const hits: Hit[] = [], gestures: Gesture[] = [];
  // Stack: three rectangles open one after the other, each on its accent, each with its words; all of it goes up and is the caption,
  // as the chapter's first window opens under it (one sound for both).
  const stack: Shots = (t) => stackShot(t, STACK_M);
  [-6.5, -1.5, 4.5].forEach((n, j) => hits.push({ t: STACK_T.open + j * STACK_T.step + THERE * STACK_T.openFor, s: `box${j}`, x: gx(n), g: [0.5, -1.5, -0.5][j], why: `rectangle ${j + 1} of "Stack windows from any app" is open` }));
  uncovered(stack, STACK_T.open, STACK_T.dock, STACK_M).forEach(({ i, t, x }) => hits.push({ t, s: `word${[2, 3, 1, 4, 2][i]}`, x, g: [-2.5, -4, -4.5, -4, -2.5][i], why: `the word "${["Stack", "windows", "from", "any", "app"][i]}" is uncovered` }));
  gestures.push({ kind: "rise", from: STACK_T.dock, to: STACK_T.docked - 3, at: wordsMove(stack), g: -3, why: "the words fly up into the caption's line" });
  hits.push({ t: bar(7, 3), s: "seat", x: 960, g: 0.5, why: "\"Stack windows from any app\" is the caption, and Calendar opens" });
  // Switch: one wide pair of rectangles, and the selection crosses from the first to the second.
  const swap: Shots = (t) => switchShot(t, SWITCH_M);
  hits.push({ t: SWITCH_T.open + SWITCH_T.openFor, s: "box1", x: gx(-2), why: "the pair of rectangles of \"Switch in place\" is open" });
  uncovered(swap, SWITCH_T.open, SWITCH_T.dock, SWITCH_M).forEach(({ i, t, x }) => hits.push({ t, s: `word${[3, 1, 2][i]}`, x, g: [-2.5, -4, -3][i], why: `the word "${["Switch", "in", "place"][i]}" is uncovered` }));
  const edge = (t: number) => swap(t)?.cells[0]?.r ?? gx(-12), blue = (t: number) => swap(t)?.cells[0]?.blue?.[1] ?? gx(-2);
  gestures.push({ kind: "zip", from: SWITCH_T.open, to: SWITCH_T.open + SWITCH_T.openFor, at: crossed(edge, SWITCH_T.open), g: -5, why: "their edge runs over the grid's lines" });
  gestures.push({ kind: "zip", from: SWITCH_T.sweep, to: SWITCH_T.sweep + SWITCH_T.sweepFor, at: crossed(blue, SWITCH_T.sweep), g: -4, why: "the selection runs over them to the second rectangle" });
  hits.push({ t: SWITCH_T.sweep + SWITCH_T.sweepFor - 1.5, s: "locks2", x: gx(8), g: 1, why: "the selection stops in the second rectangle" });
  gestures.push({ kind: "rise", from: SWITCH_T.dock, to: SWITCH_T.docked, at: wordsMove(swap), g: -3, why: "the words fly up into the caption's line" });
  hits.push({ t: home(swap, SWITCH_T.dock, SWITCH_T.docked), s: "seat", x: 960, why: "\"Switch in place\" is the caption" });
  // Move and resize: in the music's silence, one pointer pulls a rectangle open by its corner, then takes its divider home in one long
  // pull that swells on the kicks.
  const size: Shots = (t) => resizeShot(t, MOVE_M, LID);
  const corner = (t: number) => size(t)?.corner?.x ?? gx(14);
  const div = (t: number) => size(t)?.grip?.x ?? gx(-14);
  hits.push({ t: RESIZE_T.start + 0.6, s: "word0", x: gx(-7), g: -2, why: "the first two grid lines cross under the pointer" });
  hits.push({ t: RESIZE_T.pull - 0.4, s: "hold0", x: gx(-7), why: "the pointer takes the rectangle's corner" });
  gestures.push({ kind: "zip", from: RESIZE_T.pull, to: RESIZE_T.pulled, at: crossed(corner, RESIZE_T.pull), why: "the corner is pulled over the grid's lines" });
  gestures.push({ kind: "stretch", from: RESIZE_T.pull, to: RESIZE_T.pulled + 1, at: (t) => { const c = size(t)?.cells[0]; return { v: c ? clamp((c.r - c.l) / (28 * G)) : 0, x: corner(t) }; }, g: -3, why: "the rectangle grows" });
  hits.push({ t: RESIZE_T.pulled, s: "free0", x: gx(14), why: "the pointer lets go of the corner" });
  [[7.2, "Move", 520, 2], [9.4, "and resize", 960, 3], [15.4, "from", 700, 1], [17.4, "anywhere", 1100, 4]].forEach(([at, w, x, n]) => hits.push({ t: RESIZE_T.start + (at as number) + 2, s: `word${n}`, x: x as number, g: 1, why: `"${w}" comes up into place` }));
  hits.push({ t: RESIZE_T.press, s: "hold1", x: div(RESIZE_T.press), why: "the pointer takes the divider, on the first kick" });
  gestures.push({ kind: "zip", from: RESIZE_T.press + 0.6, to: RESIZE_T.release, at: crossed(div, RESIZE_T.press + 0.6), g: -2.5, why: "the divider runs over the grid's lines" });
  gestures.push({ kind: "slide", from: RESIZE_T.press, to: RESIZE_T.release, at: (t) => ({ v: (Math.abs(div(t + 0.25) - div(t - 0.25)) / 0.5) * 30, x: div(t) }), why: "the divider is dragged to the left edge, harder on every kick" });
  hits.push({ t: RESIZE_T.release, s: "grip", x: gx(-13), g: 0.5, why: "the divider reaches the edge and is let go, on the push" });
  gestures.push({ kind: "rise", from: RESIZE_T.flow, to: RESIZE_T.docked + 2, at: wordsMove(size), g: 0, why: "the headline gathers itself into the caption's line" });
  hits.push({ t: bar(29, 2), s: "seat", x: 960, g: 0.5, why: "\"Move and resize from anywhere\" is the caption" });
  return { hits, gestures };
}

// ---------------------------------------------------------------- the chapters

const ZONE_L = 288, ZONE_LINE = 576, ZONE_R = 1008, MIDDLE = 480;

function stack(): Part {
  const X = (t: number) => px(t, STACK_POINTER.at(t).x, STACK_POINTER.at(t).y);
  return {
    hits: [
      { t: seen(SK.grab - 3), s: "key1", x: 700, g: -5, why: "Shift goes down" },
      { t: seen(SK.grab), s: "down3", x: X(SK.grab), why: "the pointer takes Calendar's title bar" },
      { t: SK.lock, s: "lockm0", x: px(SK.lock, ZONE_L, MIDDLE), why: "Calendar seats in the left zone" },
      { t: seen(SK.tabPress), s: "down1", x: X(SK.tabPress), why: "the pointer takes the chat's tab" },
      { t: seen(SK.tabLift), s: "pick0", x: X(SK.tabLift), why: "the tab comes off the bar" },
      { t: SK.tabLock, s: "lockm1", x: px(SK.tabLock, ZONE_L, MIDDLE), g: 1, why: "the chat seats in the left zone" },
      { t: seen(SK.toPill), s: "down2", x: X(SK.toPill), g: 0.5, why: "one click on the bar's style button" },
      { t: SK.toPill + 1.6, s: "pilld0", x: px(SK.toPill, ZONE_L, 60), why: "the left tab bar becomes a pill" },
      { t: SK.toPill + 3.4, s: "pilld1", x: px(SK.toPill, ZONE_R, 60), why: "and the right one" },
      { t: seen(SK.pick1), s: "down0", x: X(SK.pick1), why: "Notes is clicked in the pill" },
      { t: SK.pick1 + 2, s: "flip0", x: px(SK.pick1, ZONE_R, MIDDLE), g: -2, why: "Notes comes to the front" },
      { t: seen(SK.grabIcon), s: "down5", x: X(SK.grabIcon), g: -3, why: "the pointer takes Calendar's icon in the left pill" },
      { t: seen(SK.iconLift), s: "pick1", x: X(SK.iconLift), g: 1, why: "the icon comes out of the pill in the hand" },
      { t: SK.iconLock, s: "lockm2", x: px(SK.iconLock, ZONE_R, MIDDLE), g: 1.5, why: "Calendar seats in the right zone" },
      // The added scene: the same icon out of the right pill, to the line between the zones, and the window is free of its stack.
      { t: seen(SK.freeGrab), s: "down3", x: X(SK.freeGrab), why: "the pointer takes Calendar's icon in the right pill" },
      { t: seen(SK.freeLift), s: "draw", x: X(SK.freeLift), g: 1, why: "the icon is drawn out of the pill" },
      { t: STACK_LINE + 1.5, s: "glow", x: px(STACK_LINE, ZONE_LINE, MIDDLE), why: "the line between the zones lights up" },
      { t: SK.freeLock, s: "loose", x: px(SK.freeLock, ZONE_LINE, MIDDLE), g: 1, why: "the window is out of its stack and stands free" },
      { t: seen(SK.freeClose), s: "down1", x: X(SK.freeClose), why: "its red button is clicked" },
      { t: SK.freeClose + 2.4, s: "shut", x: px(SK.freeClose, ZONE_LINE, MIDDLE), why: "the window is closed" },
      { t: seen(SK.pick2), s: "down3", x: X(SK.pick2), g: 0.5, why: "Photos is clicked in the pill" },
      { t: SK.pick2 + 2, s: "flip3", x: px(SK.pick2, ZONE_R, MIDDLE), g: -1, why: "Photos comes to the front" },
      { t: seen(SK.toBar), s: "down0", x: X(SK.toBar), why: "one click on the pill's style button" },
      { t: SK.toBar + 1.6, s: "pillu1", x: px(SK.toBar, ZONE_R, 60), why: "the right pill becomes a tab bar" },
      { t: SK.toBar + 3.4, s: "pillu0", x: px(SK.toBar, ZONE_L, 60), g: -1, why: "and the left one" },
    ],
    gestures: [
      carry(STACK_POINTER.at, SK.grab, SK.lock, "Calendar is carried to the left zone"),
      carry(STACK_POINTER.at, SK.tabLift, SK.tabLock, "the chat is carried to the left zone", 2),
      carry(STACK_POINTER.at, SK.iconLift, SK.iconLock, "Calendar's icon is carried to the right zone", -1.5),
      carry(STACK_POINTER.at, SK.freeLift, SK.freeDrop, "the icon is carried to the line between the zones", -0.5),
    ],
  };
}

/** The fan's cards: how fast they go, and across the frame with them (out to the right as it opens, back as it closes). */
const fan = (way: 1 | -1) => (t: number) => ({ v: Math.abs(deckAt(t + 0.25) - deckAt(t - 0.25)) * 60 * 900, x: 960 + (way > 0 ? -260 + 640 * deckAt(t) : -200 + 560 * deckAt(t)) });

function switching(): Part {
  // Next is bright and goes up, Previous is dull and goes down.
  return {
    hits: [
      ...WK.clicks.map((t, i): Hit => ({ t: seen(t), s: `down${[0, 5][i]}`, x: [1215, 1010][i], why: `tab ${i + 1} is clicked, its window is there` })),
      { t: when(WK.tilt, WK.deck, (t) => deckAt(t) > 0.2), s: "riffle", x: 1100, why: "the stack fans out in depth, card by card" },
      ...WK.next.flatMap((t, i): Hit[] => [
        { t: seen(t), s: i ? `key${[0, 1, 3][i]}` : "chord0", x: 820, g: i ? 0 : 0.5, why: i ? "E again: next window" : "Control, Option, E: next window" },
        { t: t + 2.6, s: `flip${[1, 0, 6][i]}`, x: 1010 + 50 * i, why: "the next window comes to the front" },
      ]),
      ...WK.prev.flatMap((t, i): Hit[] => [
        { t: seen(t), s: i ? `key${[1, 7, 2][i]}` : "chord1", x: 820, g: i ? 0 : 2.5, why: i ? "Q again: previous window" : "Control, Option, Q: previous window" },
        { t: t + 2.6, s: `flipb${[1, 4, 6][i]}`, x: 990 - 50 * i, why: "the window before it comes back" },
      ]),
      { t: Math.min(WK.flatEnd - 1.5, bar(20, 3)), s: "gather", x: 1010, why: "the fan closes: the stack is one window again" },
    ],
    gestures: [
      { kind: "sweep", from: WK.tilt, to: WK.deck, at: fan(1), g: 1.5, why: "the fan opens, and the camera swings round it" },
      { kind: "sweep", from: WK.flat, to: WK.flatEnd, at: fan(-1), g: -4.5, why: "the fan closes" },
    ],
  };
}

/** How much quieter the layouts are than their kinds' own levels, all of them alike (dB): so many in a row add up. */
const QUIETER = -3;
/**
 * The five layouts and the way back (shape.tsx, LAYOUTS), each heard as one event. `way`: from where to where the picture's weight goes as the windows
 * set out (share of the desk's width). `stands`: the windows that are home before the last one: T after the change, and where. `last`: the window that
 * completes the layout, the roundest and deepest; `g` how strong.
 */
const LAYS: { way: [number, number]; stands: [t: number, x: number, y: number, g: number][]; last: { n: number; x: number; y: number; g: number }; why: string }[] = [
  { way: [0.72, 0.4], stands: [[8.3, 240, 480, -3], [10.1, 720, 480, -1.5]], last: { n: 0, x: 1200, y: 480, g: 0 }, why: "three columns: the third window is in" },
  { way: [0.3, 0.8], stands: [[7.7, 1152, 250, -2]], last: { n: 1, x: 432, y: 480, g: 0 }, why: "one wide window and two at its side: the wide one is home" },
  { way: [0.8, 0.25], stands: [[7.6, 1080, 250, -3.5], [9.0, 1080, 700, -2.5], [10.4, 360, 250, -1]], last: { n: 2, x: 360, y: 700, g: -0.5 }, why: "four quarters: the last one, lower left, is in" },
  { way: [0.35, 0.65], stands: [[7.7, 240, 480, -2.5], [9.3, 720, 740, -3]], last: { n: 1, x: 960, y: 270, g: -1 }, why: "a drawn layout: the wide window over the two small ones is home" },
  { way: [0.5, 0.5], stands: [[8.2, 240, 480, -3.5], [9.9, 1200, 480, -2.5], [12, 720, 250, 1]], last: { n: 3, x: 720, y: 700, g: 1 }, why: "six zones: the last window, lower middle, is in" },
  { way: [0.75, 0.4], stands: [[8.9, 288, 480, -1.5]], last: { n: 4, x: 1008, y: 480, g: 0 }, why: "the two stacks are whole again" },
];

function shape(): Part {
  const X = (t: number) => px(t, shapePointer(t).x, shapePointer(t).y);
  const changes = [...HK.lay, HK.back];
  // The last window of each layout seats on the song's hit where shape.tsx puts one there; the wide layout, the drawn one and the way back are home 11 T after the change.
  const done = [LAND_HITS[0], HK.lay[1] + 11, LAND_HITS[1], HK.lay[3] + 11, LAND_HITS[3], HK.back + 11];
  /** How fast windows on their spring (shape.tsx, MOVE) set out: at their fastest 2 T after the change. */
  const setOut = (at: number, [a, b]: [number, number]) => (t: number) => {
    const f = (k: number) => spr(k, at, { w: 14, z: 1 });
    return { v: Math.max(0, f(t + 0.25) - f(t - 0.25)) * 60 * 900, x: clamp(px(t, (a + (b - a) * f(t)) * 1440, MIDDLE), 0, 1920) };
  };
  return {
    hits: [
      { t: SHAPE_CAPTION[0].at + STANDS, s: "caption", x: 960, g: 0.5, why: "\"Shape the layout\" stands" },
      ...HK.lay.map((t, i): Hit => ({ t: t + 0.8, s: `light${[0, 1, 2, 4, 3][i]}`, x: 960, g: -1 + QUIETER, why: `layout ${i + 1} of 5 lights its zones` })),
      { t: HK.back + 0.8, s: "light4", x: 960, g: -1 + QUIETER, why: "back to two zones" },
      ...LAYS.flatMap((l, i): Hit[] => [
        ...l.stands.map(([u, x, y, g], j): Hit => ({ t: changes[i] + u, s: `stand${(i + 2 * j) % 5}`, x: px(changes[i] + u, x, y), g: g + QUIETER, why: i < 5 ? `a window of layout ${i + 1} stands` : "the left stack is whole again" })),
        { t: done[i], s: `seal${l.last.n}`, x: px(done[i], l.last.x, l.last.y), g: l.last.g + QUIETER, why: l.why },
      ]),
      { t: seen(HK.press), s: "down1", x: X(HK.press), why: "the pointer takes the divider between the windows" },
      { t: seen(HK.release), s: "rest", x: X(HK.release), why: "it lets the divider go, which stays" },
      { t: seen(HK.menu), s: "down2", x: X(HK.menu), why: "right click on the tab" },
      { t: HK.menu + 1.6, s: "tick1", x: X(HK.menu) + 80, why: "the tab's menu opens" },
      { t: seen(HK.split), s: "down4", x: X(HK.split), g: 0.5, why: "Split Below is clicked" },
      { t: HK.seated, s: "lockl2", x: px(HK.seated, RL.x + RL.w / 2, RL.y + RL.h / 2), why: "the new lower zone is filled" },
    ],
    gestures: [
      ...LAYS.map((l, i): Gesture => ({ kind: "push", from: changes[i], to: changes[i] + 9, at: setOut(changes[i], l.way), g: [2, -1.5, -0.5, -1, 1, 2][i] + QUIETER, why: i < 5 ? `the windows set out for layout ${i + 1}` : "the windows go back to two stacks" })),
      { kind: "glide", from: HK.press, to: HK.release, at: (t) => ({ v: (Math.abs(X(t + 0.25) - X(t - 0.25)) / 0.5) * 30, x: X(t) }), why: "the divider moves, and both windows with it" },
    ],
  };
}

function moving(): Part {
  const X = (t: number) => px(t, movePointer(t).x, movePointer(t).y);
  return {
    hits: [
      { t: MK.open + 1.5, s: "open2", x: px(MK.open + 12, 800, 360), why: "a small folder of photographs opens" },
      { t: MOVE_HINTS[0].holds![0][0], s: "chord2", x: 700, g: -3, why: "Option and Command go down" },
      { t: seen(MK.grab), s: "down0", x: X(MK.grab), why: "the pointer takes the window by its middle" },
      { t: seen(MK.drop), s: "set", x: X(MK.drop), g: 1.5, why: "the window is set down" },
      { t: seen(MK.r1), s: "down5", x: X(MK.r1), why: "right button down near the upper left corner" },
      { t: seen(MK.r1up), s: "up0", x: X(MK.r1up), g: 3, why: "it lets go: the window has its new size" },
      { t: seen(MK.r2), s: "down1", x: X(MK.r2), why: "right button down near the lower right corner" },
      { t: seen(MK.r2up), s: "locks1", x: X(MK.r2up), g: 0.5, why: "it lets go: the window fills the zone" },
    ],
    gestures: [carry(movePointer, MK.grab, MK.drop, "the window is carried to the left zone", 1)],
  };
}

/** The message field in the Assistant's window (upper right zone), as it stands with the photograph in it. */
const WINDOW = stackFrame(RU, true);
const FIELD = fieldRect(WINDOW.w, WINDOW.h, 1);
/** The letters of the typed line that are heard: about every second one, never evenly, and none beside the send button's own sound. */
const LETTERS = { of: 19, heard: [0, 3, 5, 9, 11, 16, 18] };

function files(): Part {
  const X = (t: number) => px(t, filesPointer(t).x, filesPointer(t).y);
  const inField = (t: number, u: number) => px(t, WINDOW.x + FIELD.x + u * FIELD.w, WINDOW.y + FIELD.y + FIELD.h / 2);
  return {
    hits: [
      { t: FK.grab, s: "down3", x: X(FK.grab), why: "the pointer takes a photograph in the folder" },
      { t: FK.grab + 2, s: "print", x: X(FK.grab + 2), why: "the photograph is lifted off the others" },
      { t: FK.tab, s: "pillu0", x: X(FK.tab), g: 0.5, why: "the Assistant's tab is marked under the photograph" },
      { t: seen(FK.front), s: "flip1", x: px(FK.front, 1040, 250), why: "the Assistant comes to the front by itself" },
      { t: FK.drop, s: "nest", x: X(FK.drop - 3.5), g: 1, why: "the photograph has fallen into the message field" },
      ...LETTERS.heard.map((n, i): Hit => ({ t: seen(FK.type + ((FK.typed - FK.type) * n) / (LETTERS.of - 1)), s: `typed${i}`, x: inField(FK.type, 0.06 + 0.02 * n), g: [0, -2, -1, -3, -1.5, -2, 0][i], why: "the line under it types itself" })),
      { t: FK.send + 1, s: "ready", x: inField(FK.send, 0.95), why: "the send button turns on" },
      // The message is sent, and answered.
      { t: seen(FK.click), s: "down2", x: X(FK.click), g: 0.5, why: "the send button is clicked" },
      { t: FK.flown, s: "catch", x: inField(FK.flown, 0.85), g: 2, why: "the photograph and the line stand in the conversation" },
      ...ANSWERS.map((t, i): Hit => ({ t: t + 1, s: `light${[2, 0, 1][i]}`, x: inField(t, 0.2), g: [1.5, 0, -1][i], why: ["the Assistant's answer begins", "its first day", "and what to do on it"][i] })),
    ],
    gestures: [
      carry(filesPointer, FK.grab, FK.drop - 3.5, "the photograph is carried to the Assistant's tab, and down over the message", 2),
      { kind: "climb", from: FK.fly, to: FK.flown + 1, at: (t) => ({ v: Math.max(0, flownAt(t + 0.25) - flownAt(t - 0.25)) * 60, x: inField(t, 0.5) }), g: -1, why: "the message flies up out of the field" },
    ],
  };
}

function touching(): Part {
  const X = (t: number) => px(t, tipAt(t).x, tipAt(t).y);
  return {
    hits: [
      { t: TK.pills + 3.5, s: "pilld1", x: px(TK.pills, RU.x + RU.w / 2, 60), g: -2, why: "the tab bars draw together into pills for the finger" },
      { t: TOUCH_CAPTION[0].at + STANDS, s: "caption", x: 960, g: -1, why: "\"Tap and drag on a touchscreen Mac\" stands" },
      { t: seen(TK.tap1), s: "tap0", x: X(TK.tap1), g: 0.5, why: "a fingertip on the pill" },
      { t: TK.tap1 + 2.2, s: "pillu1", x: X(TK.tap1), g: -2, why: "the pill opens at a finger's size" },
      { t: seen(TK.press), s: "tap2", x: X(TK.press), why: "a fingertip on Photos" },
      { t: seen(TK.lift), s: "pick2", x: X(TK.lift), g: 1, why: "Photos comes out of the pill under the finger" },
      { t: seen(TK.drop), s: "lockl3", x: px(TK.drop, RL.x + RL.w / 2, RL.y + 200), why: "Photos seats in the lower zone" },
    ],
    gestures: [carry(tipAt, TOUCH_DRAG.from, TOUCH_DRAG.to, "Photos is carried to the lower zone", -1)],
  };
}

function displays(): Part {
  const S = (t: number, u: number) => onDevice("studio", t, u, 0.5);
  return {
    hits: [
      // One phrase of the song: two touches of light on its first hit, then the headline, clear of the first window's knock; a knock on each
      // of the other three.
      ...DK.zones.slice(0, 2).map((t, i): Hit => ({ t: t + 0.8, s: `light${i}`, x: S(t, [1 / 6, 1 / 2][i]), g: 1, why: ["the zones of the second display light up", "and run across it"][i] })),
      { t: bar(39, 2.5), s: "caption", x: 960, g: 0.5, why: "\"Each display keeps its own layout\" stands, and all three zones are lit" },
      ...DK.snaps.map((t, i): Hit => ({ t: seen(t), s: ["lockl4", "lockl1", "lockl0"][i], x: S(t, [1 / 6, 1 / 2, 5 / 6][i]), g: [-1, -1, 1.5][i], why: `a window lands in column ${i + 1} of the second display` })),
    ],
  };
}

/** Where the end card's words stand in the frame (their middles, near enough for the ear). */
const LINE_X = [1056, 1127, 1213, 1366, 1524, 1617, 1698], FREE_X = [1278, 1327, 1392, 1476];
/**
 * The end card. What arrives is heard as it arrives, each in the voice its kind has in the film: the icon as in the title, the words with
 * the opening question's touches. The song thins out under it, so all of it is small.
 */
function ending(): Part {
  return {
    hits: [
      { t: E.iconLands, s: "seat", x: 1392, g: -1, why: "the icon lands, on the hit" },
      { t: E.iconLands + 11.5, s: "light1", x: 1392, g: 2.5, why: "its front window is drawn and fills" },
      { t: E.iconSet, s: "locks3", x: 1240, g: -1, why: "the window behind it swings out into its place, on the hit" },
      { t: E.nameSet, s: "roll", x: 1400, g: 2, why: "the name's letters come out from behind the icon, one by one" },
      { t: E.nameSet, s: "name", x: 1560, g: 1, why: "\"Multisway\" is complete" },
      ...E.line.map((t, i): Hit => ({ t, s: `say${[0, 1, 2, 3, 1, 2, 4][i]}`, x: LINE_X[i], g: [1.5, -1, 1, 0, -0.5, -1, 1.5][i], why: `the word "${"Stack and switch windows on your Mac".split(" ")[i]}"` })),
      ...E.free.slice(0, 3).map((t, i): Hit => ({ t, s: `say${[1, 3, 2][i]}`, x: FREE_X[i], g: [1, -0.5, 1][i], why: `the word "${["Free", "and", "open"][i]}"` })),
      { t: E.lineDone, s: "group1", x: FREE_X[3], g: 1.5, why: "\"source\": the words are complete, on the first stop hit" },
      { t: E.seated, s: "button", x: 1392, g: 0.5, why: "the button has sprung up and sits, on the last hit" },
      { t: E.url + 5.4, s: "say4", x: 1392, g: -4, why: "the address stands under it" },
      { t: E.credit + 6.4, s: "say1", x: 1392, g: -6, why: "the credit stands" },
      { t: E.beats[0], s: "heart0", x: 1530, why: "its heart beats" },
      { t: E.beats[1], s: "heart1", x: 1530, g: -2.5, why: "twice" },
      { t: seen(E.click), s: "press", x: 1550, why: "the pointer presses the button" },
      { t: E.swapped, s: "catch", x: 1392, g: 1, why: "the address stands in the button" },
    ],
    gestures: [
      { kind: "climb", from: E.swap, to: E.swapped + 1, at: (t) => ({ v: Math.max(0, swapAt(t + 0.25) - swapAt(t - 0.25)) * 60, x: 1392 }), why: "the address rises into the button and pushes the label out" },
    ],
  };
}

const PARTS: Part[] = [opening(), headlines(), stack(), switching(), shape(), moving(), files(), touching(), displays(), ending()];
export const HITS: Hit[] = PARTS.flatMap((p) => p.hits).sort((a, b) => a.t - b.t);
export const GESTURES: Gesture[] = PARTS.flatMap((p) => p.gestures ?? []).sort((a, b) => a.from - b.from);
