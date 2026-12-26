import { STUDIO_SFX, type StudioSfxName } from "./sfx.gen";
import { CAPTIONS, END_MOVE, MOVES, TITLE_LAND, camAt, camSpeed, easeInOut, fitToRests, travelPx } from "./camera";
import { BEAT, FRAME, HALF, TPS, T, bar, bb } from "./timeline";
import { COUNT_AT, OPEN, PILE, SWAP, TAB_LIGHTS, pileFlight } from "./open";
import { SK, STACK_HINTS, stackPointer } from "./stack";
import { INTRO as INTRO_SWITCH, STEPS, SWITCH_HINTS, WK, switchPointer } from "./switch";
import { RIGHT2 } from "./stack";
import { HK, LAND_HITS, LAND_RECTS, LAYOUT_MENU, LAYOUT_RECTS, RL, SHAPE_HINTS, SNAP_RECTS, SNAP_TRAVEL, SNAPS, shapePointer } from "./shape";
import { MK, MOVE_HINTS, movePointer } from "./move";
import { TOUCH_HINTS, UK, fingerDown, tipAt } from "./touch";
import { E } from "./end";
import { DUR, IO, OUT } from "./kit";
import { LEFT, RIGHT, WL, WR } from "./desk";
import { laptopY } from "./Stage";
import { deskToFrame, screenOf } from "./world";

// The studio cut's sound effects as a list of cues, for the offline mixer. Every cue is
// derived from the picture's exported key times and motion functions (camera.ts MOVES, CAPTIONS,
// END_MOVE, BREATH, TITLE_LAND; the scenes' SK, WK, HK, MK, UK, E, SWAP, PILE, OPEN, SNAPS, LAND_HITS,
// the hint chips and the exported pointer paths) or from the music grid (timeline.ts `bb`), so retiming
// the picture retimes the sound. Times are in T (1/34 s); scripts/export-studio-cues.ts writes them in
// seconds and the mixer renders them.
//
// ---------------------------------------------------------------- the rules
//
// 1. START. A sound for something that starts or appears (a press, a key, a chip, a tab switch, a
//    reveal) sits on the first output frame that shows it (`start`), or on the sixteenth itself when
//    the event is on the music's grid. A fade-in sounds on the first frame where it is half visible.
// 2. LANDING. An impact (snap, knock, landing, seat) sits on the first output frame at which the moving
//    thing is at rest (`landing`): the first frame whose whole shutter (centre - 1/6 frame, blur.tsx)
//    shows the motion at 99.5 % of its travel or more (on this film's curves within 2 frame px of its place,
//    about a frame before the curve's mathematical end). When a sixteenth of the music lies within -1..+2 frames of that frame,
//    the sound goes on the sixteenth (a hit a few ms off the band's own flams). Checked against
//    rendered frames.
// 3. A sound that goes with the START of a motion is a lift or a soft whoosh, never a click.
// 4. SWELLS (camera, carried windows, slides) put their centre (the 250 Hz high-passed envelope's
//    +-3 dB midpoint, sfx.gen.ts "peak") on the motion's speed peak, found from the motion itself
//    (camSpeed, the pointer paths), not assumed at the middle.
// 5. LEVELS. Each cue names its family (`fam`); the mixer sets a family's level against the music at the
//    cue's own moment (LEVELS below: heard in its best octave, never more than a set amount over the music
//    broadband). Families
//    without a target are set by hand here.

/**
 * `v` says how the cue relates to the picture: "start", "arrive" (a landing at rest: `box` is the object
 * at rest in frame px, `restF` the rest frame found here, for the landing check), "swell" or "music".
 */
export type Cue = { t: number; s: StudioSfxName; g: number; n?: string; x?: number; v?: "start" | "arrive" | "swell" | "music"; duck?: boolean; hp?: number; tail?: number; fam?: string; box?: number[]; restF?: number; pbox?: number[] };

const cues: Cue[] = [];
const add = (t: number, s: StudioSfxName, g: number, n: string, extra: Partial<Cue> = {}) => cues.push({ t, s, g, n, x: t, ...extra });

// ---------------------------------------------------------------- helpers

const F = FRAME;
/** The first output frame (in T) that shows an event starting at `t`. */
const shownAt = (t: number) => Math.ceil(t / F - 1e-9) * F;
/** The first output frame (in T) that shows a change cut at kit.tsx `cutAt(t)` (a half-frame boundary). */
const cutShown = (t: number) => (Math.round(t / F - 0.5) + 1) * F;
const SIXTEENTH = BEAT / 4;
const nearestSixteenth = (t: number) => bar(1) + Math.round((t - bar(1)) / SIXTEENTH) * SIXTEENTH;
const onGrid = (t: number) => Math.abs(t - nearestSixteenth(t)) < 0.02;
const start = (t: number, s: StudioSfxName, g: number, n: string, extra: Partial<Cue> = {}) => add(onGrid(t) ? t : shownAt(t), s, g, n, { v: "start", x: t, ...extra });
/** A fade-in over `dur` T from `t0` on `ease`: the first frame at which it is half in. */
const visible = (t0: number, dur: number, ease: (x: number) => number = IO) => {
  for (let f = Math.floor(t0 / F); ; f++) if (ease((f * F - t0) / dur) >= 0.5) return f * F;
};
/** The first output frame (in T) at which a fade-in from t0 over dur reaches `level` (default: first visibly there, 4 %). */
const firstSeen = (t0: number, dur: number, ease: (x: number) => number, level = 0.04) => {
  for (let f = Math.ceil(t0 / F - 1e-9); ; f++) if (ease((f * F - t0) / dur) >= level) return f * F;
};
/** A swell or music-locked cue, placed as is. */
const at = (t: number, s: StudioSfxName, g: number, n: string, extra: Partial<Cue> = {}) => add(t, s, g, n, { v: "swell", ...extra });

/** The landing rule (2): the first frame whose shutter shows `progress` at 98 % or more, after t0. */
const REST_AT = 0.995;
const SHUTTER_HALF = 1 / 6;
function restFrame(progress: (t: number) => number, t0: number, restAt = REST_AT): number {
  for (let f = Math.ceil(t0 / F); f < Math.ceil(t0 / F) + 600; f++) if (progress((f - SHUTTER_HALF) * F) >= restAt) return f;
  throw new Error(`cues.ts: no rest after T ${t0}`);
}
/** A motion on `ease` from t0 over dur, as 0..1 progress. */
const eased = (ease: (x: number) => number, t0: number, dur: number) => (t: number) => (t <= t0 ? 0 : t >= t0 + dur ? 1 : ease((t - t0) / dur));
/** A MacBook desk rect (desk points, as the scenes lay them out) in frame px at time t. */
function macBox(t: number, r: { x: number; y: number; w: number; h: number }): number[] {
  const cam = camAt(t);
  const scr = screenOf("macbook");
  const a = deskToFrame(cam, scr, r.x, laptopY(r.y));
  const b = deskToFrame(cam, scr, r.x + r.w, laptopY(r.y + r.h));
  return [a.x, a.y, b.x - a.x, b.y - a.y];
}
/** A Studio Display rect (its interface points, Stage.tsx STUDIO_UI: drawn onto its desk at desk.w / 1000) in frame px at time t. */
function studioBox(t: number, r: { x: number; y: number; w: number; h: number }): number[] {
  const cam = camAt(t);
  const scr = screenOf("studio");
  const k = scr.desk.w / 1000;
  const a = deskToFrame(cam, scr, r.x * k, r.y * k);
  const b = deskToFrame(cam, scr, (r.x + r.w) * k, (r.y + r.h) * k);
  return [a.x, a.y, b.x - a.x, b.y - a.y];
}
/**
 * A landing (rule 2). `progress` is the motion's own progress, `t0` when it starts. The sound sits on
 * the rest frame, or on a sixteenth within -1..+2 frames of it.
 */
function landing(progress: (t: number) => number, t0: number, s: StudioSfxName, g: number, n: string, box?: number[], extra: Partial<Cue> = {}, restAt = REST_AT) {
  const f = restFrame(progress, t0, restAt);
  const rest = f * F;
  const grid = nearestSixteenth(rest);
  const t = grid - rest >= -F - 1e-6 && grid - rest <= 2 * F + 1e-6 ? grid : rest;
  add(t, s, g, n, { v: "arrive", x: rest, restF: f, box, ...extra });
  return t;
}
type Pt = { x: number; y: number };
/** The time of a path's fastest point between from and to. */
function fastest(path: (t: number) => Pt, from: number, to: number) {
  let best = -1;
  let tb = from;
  for (let t = from; t <= to; t += 0.1) {
    const a = path(t - 0.25);
    const b = path(t + 0.25);
    const v = Math.hypot(b.x - a.x, b.y - a.y);
    if (v > best) {
      best = v;
      tb = t;
    }
  }
  return tb;
}
/** Where a path starts and stops moving between from and to (more than 0.2 pt per T). */
function runOf(path: (t: number) => Pt, from: number, to: number) {
  let a = -1;
  let b = -1;
  for (let t = from; t <= to; t += 0.1) {
    const p = path(t);
    const q = path(t + 0.1);
    if (Math.hypot(q.x - p.x, q.y - p.y) > 0.02) {
      if (a < 0) a = t;
      b = t;
    }
  }
  return { from: a, to: b };
}

/** Round-robin over a family's variants, so repeats never sound stamped. */
function cycle<N extends StudioSfxName>(list: readonly N[]): () => N {
  let i = 0;
  return () => list[i++ % list.length];
}
// Kit v4: clicks and keys with a 3.4-4.6 kHz edge; chips tuned to D# and F# (tones of every chord in the film's bars).
const mouseDown = cycle(["clickDown2", "clickDown3", "clickDown1"] as const);
const mouseUp = cycle(["clickUp1", "clickUp2", "clickUp3"] as const);
const key = cycle(["keyE1", "keyE3", "keyE2", "keyE4"] as const);
const chip = cycle(["chipTDs5", "chipTFs5", "chipTFs4"] as const);
const caption = cycle(["caption1", "caption2", "caption3"] as const);
/** Landings (kit v4): tuned tocks; a run of them plays a figure on D# and F# (in every chord of the film's bars). */
const snap = cycle(["tockDs5", "tockFs5", "tockFs4", "tockDs4"] as const);
/** A second window coming to rest a few frames after the first: a soft settle, no click. */
const settle = cycle(["settleFs5", "settleDs5", "settleFs4"] as const);
void settle;
const lift = cycle(["lift2", "lift1", "lift3"] as const);
const tap = cycle(["tap1", "tap2", "tap3"] as const);
const flipUp = cycle(["flickUp1", "flickUp2"] as const);
const flipDown = cycle(["flickDown1", "flickDown2"] as const);
const slide = cycle(["slide040a", "slide040b"] as const);
/** The opening swell whose rise fits between a window's first frame and its rest frame (the swell never starts before the window shows). */
const opens = (riseT: number): StudioSfxName => (riseT / TPS < 0.3 ? "open020" : riseT / TPS < 0.4 ? "open030" : "open040");
void opens; // the untuned opens of kit v3, kept for reference (the cues use the tuned openT seats)

/**
 * Family levels against the music at the cue's own moment (the music over 250 ms): [best, ceiling]. The
 * cue's best octave band (where it is heard over the music) is brought to `best` dB over the music's, but its
 * broadband level may not exceed the music's by more than `ceiling` dB.
 */
export const LEVELS: Record<string, [best: number, ceiling: number, floor?: number]> = {
  // A third number: the audibility floor in a short window (-3..+60 ms round the hit, best
  // octave against the music in that window), for transients the music would mask.
  pointer: [6, 3, -3],
  keys: [7, 2, -3],
  chips: [5, -4, -8],
  tabs: [5, 0, -6],
  landings: [9, 2, -3],
  lifts: [4, -6],
  opens: [4, -4],
  slides: [3, -6],
  flips: [6, -2],
  touch: [7, 2, -4],
  air: [2, -10],
  carry: [6, -3],
};

// ---------------------------------------------------------------- pointer, keys, chips, captions

/** The pointer of the chapter playing at t (desk points), for the frame check's box round a press. */
const pointerAt = (t: number): Pt | null => (t >= T.stack && t < T.switch ? stackPointer(t) : t >= T.switch && t < T.shape ? switchPointer(t) : t >= T.shape && t < T.move ? shapePointer(t) : t >= T.move && t < T.displays ? movePointer(t) : null);
const pressBox = (t: number) => {
  const p = pointerAt(t);
  return p ? macBox(t, { x: p.x - 50, y: p.y - 40, w: 100, h: 80 }) : undefined;
};
const press = (t0: number, t1: number, n: string, g = 0.6) => {
  start(t0, mouseDown(), g, `${n}: button down`, { fam: "pointer", pbox: pressBox(t0) });
  start(t1, mouseUp(), g * 0.85, `${n}: button up`, { fam: "pointer" });
};
/** A click: the scenes draw it as pressOf(t, k, k + 2). */
const click = (k: number, n: string, g = 0.6) => press(k, k + 2, n, g);

/** Every hint chip as the film shows it (Studio.tsx keeps them to the camera's rests), and its key presses. */
const LARGE_KEYS = new Set(["↩"]);
function hints(items: { at: number; out: number; keys?: string[]; label: string; presses?: number[] }[]) {
  for (const h of items.map(fitToRests)) {
    start(h.at, chip(), 0.5, `hint chip in: ${h.label}`, { fam: "chips" });
    const large = (h.keys ?? []).some((k) => LARGE_KEYS.has(k));
    let big = 0;
    for (const p of h.presses ?? []) start(p, large ? (big++ % 2 ? "keyELarge2" : "keyELarge1") : key(), 0.7, `key press: ${(h.keys ?? []).join("")}`, { fam: "keys" });
  }
}
hints(STACK_HINTS);
hints(SWITCH_HINTS);
hints(SHAPE_HINTS);
hints(MOVE_HINTS);
hints(TOUCH_HINTS);

/** Each chapter sentence arriving: the faintest breath of air, centred where it moves fastest on its way in (30 %). */
const CAPTION_PEAK = 0.3;
for (const c of CAPTIONS) {
  if (c.kind === "title") continue;
  at(c.in.at + CAPTION_PEAK * c.in.dur, caption(), 1.2, `caption in: ${c.id}`, { fam: "air" });
}

// ---------------------------------------------------------------- camera

/** When the camera is fastest in [from, to], by the picture's own measure. */
function peakOf(from: number, to: number) {
  let best = -1;
  let tb = from;
  for (let t = from; t <= to; t += 0.02) {
    const v = camSpeed(t);
    if (v > best) {
      best = v;
      tb = t;
    }
  }
  return { t: tb, speed: best };
}
export const MOVE_PEAKS: { from: number; to: number; peak: number; speed: number; s: StudioSfxName; travel?: number; zoom?: number; pan?: number }[] = [];

/**
 * Every camera move gets its own sound, read from the move itself (not from framing names, which the
 * picture may add to): its kind from the change of the frame's width (narrower: a push, the glide rises; wider: a
 * pull-out, it falls) and of its centre (sideways by more than the zoom: a pan, an arch across the stereo field in
 * the camera's direction), its file from its length in half-beats (kit v4: 2 to 6), its level from its size (the
 * largest distance a frame point travels over the move, travelPx): a small move is quiet. The sound's centre sits on
 * the move's speed peak (rule 4). A move that zooms and also travels sideways by more than a quarter of the frame
 * gets a quieter pan under its push or pull.
 */
const HB_KIT = [2, 3, 4, 5, 6];
const hbOf = (m: { from: number; to: number }) => HB_KIT.reduce((a, b) => (Math.abs(b - (m.to - m.from) / HALF) < Math.abs(a - (m.to - m.from) / HALF) ? b : a));
/** The size of a move: frame px the farthest-travelling frame point covers (camera.ts travelPx). */
const sizeGain = (travel: number) => Math.min(0.72, Math.max(0.1, 0.8 * (travel / 1100) ** 0.75));
function moveShape(m: { from: number; to: number }) {
  const a = camAt(m.from + 1e-6);
  const b = camAt(m.to - 1e-6);
  const zoom = Math.log2(a.w / b.w); // > 0: the frame narrows (push)
  const pan = (b.cx - a.cx) / Math.min(a.w, b.w); // frame widths travelled sideways (> 0: right)
  return { zoom, pan, travel: travelPx(m.from, m.to) };
}
const camVariant: Record<string, number> = { push: 0, pull: 0, pan: 0 };
const nextVariant = (k: string) => "abc"[camVariant[k]++ % 3];
function cameraMove(m: { from: number; to: number; a: string; b: string }, gainScale = 1, label = "") {
  const { t: peak, speed } = peakOf(m.from, m.to);
  const { zoom, pan, travel } = moveShape(m);
  const hb = hbOf(m);
  const kind = Math.abs(zoom) >= 0.08 ? (zoom > 0 ? "push" : "pull") : "pan";
  const name = `cam${kind === "push" ? "Push" : kind === "pull" ? "Pull" : "Pan"}${hb}${kind === "pan" ? (pan >= 0 ? (camVariant.pan++ % 2 ? "c" : "a") : "b") : nextVariant(kind)}` as StudioSfxName;
  // Inside the music's two quiet passages (the gap before the push, the break's silence) the camera's swell is kept
  // low, so the gap is heard as a gap.
  const quiet = (peak > bb(2, 3) && peak < bb(2, 4.5)) || (peak > bb(25, 3) && peak < bb(26, 3));
  const g = (quiet ? Math.min(0.2, sizeGain(travel)) : sizeGain(travel)) * gainScale;
  at(peak, name, g, `camera ${m.a} -> ${m.b}${label} (${kind}, ${hb} half-beats, ${Math.round(travel)} px)`);
  MOVE_PEAKS.push({ from: m.from, to: m.to, peak, speed, s: name, travel, zoom, pan });
  if (kind !== "pan" && Math.abs(pan) > 0.25) {
    const side = `camPan${hb}${pan >= 0 ? "a" : "b"}` as StudioSfxName;
    at(peak, side, g * 0.55, `camera ${m.a} -> ${m.b}: the sideways part of the move`);
  }
}

/** The chapter breaths: out to the apex on the chapter's downbeat and straight back in (camera.ts BREATH): one sound each. */
const CHAPTER_ACCENT: Record<number, StudioSfxName> = { 11: "accentSwitch", 17: "accentShape", 23: "accentMove" };
const inBreath = new Set<number>();
for (const n of [11, 17, 23]) {
  const apex = bb(n, 1);
  const out = MOVES.find((m) => Math.abs(m.to - apex) < 1e-6);
  const back = MOVES.find((m) => Math.abs(m.from - apex) < 1e-6);
  // The chapter's arrival: a tuned accent on the downbeat (the bass under it: B, G#, B).
  at(apex, CHAPTER_ACCENT[n], 0.5, `chapter accent on ${n}:1`, { v: "music" });
  if (!out || !back) continue; // not one breath: each move is sounded by the loop below
  const o = Math.round((out.to - out.from) / HALF);
  const i = Math.round((back.to - back.from) / HALF);
  const s = `outInT${o}${i}${n === 17 ? "b" : "a"}` as StudioSfxName;
  if (!(s in STUDIO_SFX)) continue;
  // One sound for the whole breath, its apex (the kit's designed "mark") on the downbeat, its size from the moves.
  const g = Math.max(sizeGain(moveShape(out).travel), sizeGain(moveShape(back).travel));
  at(apex, s, g, `camera: chapter breath, out and in, apex on ${n}:1`);
  for (const m of [out, back]) {
    const p = peakOf(m.from, m.to);
    MOVE_PEAKS.push({ from: m.from, to: m.to, peak: p.t, speed: p.speed, s, ...moveShape(m) });
  }
  inBreath.add(out.from).add(back.from);
}
for (const m of MOVES) if (!inBreath.has(m.from)) cameraMove(m);

// ---------------------------------------------------------------- 0:00 the pile, the question, the drop

/** The picture fades up from black over 12 T (Studio.tsx): a breath of air as it clears. */
at(7, "bloomB", 0.16, "fade up from black");
// The pile: each window opens from the Dock (open.tsx `windowOpen`, OUT over OPEN.dur): a soft swell
// that rises with it and seats with a faint glass tick on its rest frame (kit: open0xx, lead = the seat).
PILE.slice(1).forEach((w, i) => {
  const f = restFrame(eased(OUT, w.at, OPEN.dur), w.at);
  // Set by hand: the intro's music is low-passed, so its level per band says nothing about what is heard
  // (levelled, these went under the picture's motion).
  // Each seat is a tuned blip, climbing the intro's chord as the pile builds (kit v4 openT).
  const PILE_FIG = ["openTDs5", "openTFs5", "openTGs5", "openTAs5", "openTCs6", "openTAs5", "openTCs6", "openTDs5"] as const;
  add(f * F, PILE_FIG[i % PILE_FIG.length], 0.45 + 0.012 * i, `pile window ${i + 2} opens, seated at rest`, { v: "arrive", x: f * F, restF: f, box: macBox(f * F, w.rect) });
});
// The drop is one phrase, read from the flight itself (open.tsx `pileFlight`): the launch when the first
// window leaves (a start of motion: a chirp and a lift of air, no click), a swell that rises with the flight and is
// loudest at its fastest moment (the 808's push), gone 50 ms after it so the 808 carries the impact, and the landing
// on the downbeat as the effects layer's biggest moment: a chord of tuned tocks (B3, D#4, F#4 over the B bass), the
// carved title hit, and nothing else (no lift ticks under the 808).
const flightAll = (t: number) => Math.min(...PILE.map((_, i) => Math.min(1, Math.max(0, pileFlight(i, t)))));
const flightMean = (t: number) => PILE.reduce((s, _, i) => s + Math.min(1, Math.max(0, pileFlight(i, t))), 0) / PILE.length;
let launchAt = SWAP.at - 30;
// the first moment any window has left (on the grid, 2:4, when the picture launches there)
for (let t = SWAP.at - 30; t < SWAP.land; t += 0.01) if (flightMean(t) > 0) { launchAt = onGrid(t) ? nearestSixteenth(t) : t; break; }
let flightPeak = launchAt;
{
  let best = -1;
  for (let t = launchAt; t < SWAP.land; t += 0.05) {
    const v = flightMean(t + 0.25) - flightMean(t - 0.25);
    if (v > best) { best = v; flightPeak = t; }
  }
}
start(launchAt, "dropLaunch", 0.6, "the drop: the pile launches", { v: "start", pbox: macBox(launchAt, { x: 0, y: 24, w: 1440, h: 876 }) });
at(flightPeak, "dropSwell", 0.7, "the drop: the flight swells to its fastest point (the 808's push) and hands off", { v: "swell" });
const dropLand = landing(flightAll, launchAt, "landChord", 1.1, "the drop: both stacks land (3:1): a chord of tocks", macBox(SWAP.land + 6, WR), { duck: true });
void WL;
add(TITLE_LAND, "titleHit", 0.7, "the title lands complete on the drop (3:1)", { v: "music", duck: true });
void dropLand;
// The tabs light up one per sixteenth from bar 4 (open.tsx tidyScene: a 3 T fade each): a tick on every
// second one only (on the eighths), each on its highlight's half-visible frame, rising.
/**
 * The camera goes in onto the tab bars and every window, now a tab, lights up in turn (open.tsx TAB_LIGHTS:
 * one per sixteenth from bar 4, each over 3 T): every light sounds, a tuned blip on its half-lit frame, climbing the
 * D# minor pentatonic (kit v4 blips), so the nine lights are a run up the scale in the track's tempo.
 */
const CLIMB = ["blipDs5", "blipFs5", "blipGs5", "blipAs5", "blipCs6", "blipDs6", "blipFs6", "blipGs6", "blipAs6"] as const;
// Each light comes on in one step at kit.tsx cutAt(at), the first frame boundary after its sixteenth (open.tsx): the
// blip sounds on the sixteenth itself (rule 1: the event is on the grid), 0 to 1 frame before the light shows.
TAB_LIGHTS.at.forEach((t0, i) => start(t0, CLIMB[i % CLIMB.length], 0.55, `tab ${i + 1} lights up`, { fam: "tabs" }));
void COUNT_AT;
void LEFT;
void RIGHT;

// ---------------------------------------------------------------- 0:07 Stack

{
  const f = restFrame(eased(OUT, SK.open, OPEN.dur), SK.open);
  add(f * F, "openTFs5", 0.7, "Stack: a new window opens, seated at rest", { v: "arrive", restF: f, fam: "opens" });
}
press(SK.grab, SK.drop, "Stack: Shift-drag the window");
start(SK.grab, lift(), 0.55, "Stack: window lifts", { fam: "lifts" });
{
  const run = runOf(stackPointer, SK.grab, SK.drop);
  at(fastest(stackPointer, run.from, run.to), "camPan3a", 0.3, "Stack: window carried right", { fam: "carry" });
}
// Let go over the zone: the window travels into it (kit.tsx carryWin: IO over DUR.LAND), a short pass at its
// fastest point (the middle of the IO), and snaps at rest.
at(SK.drop + DUR.LAND / 2, "camPan2c", 0.3, "Stack: the window travels into the zone", { fam: "carry" });
landing(eased(IO, SK.drop, DUR.LAND), SK.drop, snap(), 0.8, "Stack: window snaps into the right zone", macBox(SK.drop + DUR.LAND + 2, WR), { fam: "landings" });
press(SK.tabPress, SK.tabDrop, "Stack: drag a tab");
start(SK.tabLift, lift(), 0.5, "Stack: tab lifts", { fam: "lifts" });
{
  const run = runOf(stackPointer, SK.tabLift, SK.tabDrop);
  at(fastest(stackPointer, run.from, run.to), "camPan3b", 0.28, "Stack: tab carried left", { fam: "carry" });
}
// Dropped: the chat grows out of the tab's icon into the left zone (kit.tsx arrive: OUT over DUR.LAND):
// a soft opening with it, the snap when it is at rest.
start(SK.tabDrop, lift(), 0.45, "Stack: the chat grows out of its tab", { fam: "lifts" });
// The growth itself carries a small tonal arch (without it 0.2 s of visible motion had no sound, as
// the snap sits on the true rest frame), centred where OUT is fastest (its first third).
at(SK.tabDrop + DUR.LAND * 0.3, "camPan2b", 0.3, "Stack: the chat grows into the left zone", { fam: "carry" });
// The chat grows on OUT (a long, slow settle over a large rect): rendered frames show it still moving 1.4
// frames after the 99.5 % frame (f802 is its last change), so it lands at 99.8 % and then on the sixteenth at f802 (between the 2 px rest, f799, and the last changed pixel, f802).
landing(eased(OUT, SK.tabDrop, DUR.LAND), SK.tabDrop, snap(), 0.75, "Stack: the chat snaps into the left zone", macBox(SK.tabDrop + DUR.LAND + 2, WL), { fam: "landings" }, 0.998);
click(SK.toPill, "Stack: style button");
// The tab bars become pills (STEP on IO from toPill + 0.5): a slide centred on its fastest point.
at(SK.toPill + 0.5 + DUR.STEP / 2, slide(), 0.9, "Stack: tab bars slide into pills", { fam: "slides" });
start(SK.near, lift(), 0.4, "Stack: pill expands under the pointer", { fam: "lifts" });
click(SK.pick, "Stack: app in the pill");
// The window comes forward at once (stack.tsx: in front from the frame after the click, no reveal): a tuned
// swap on that frame.
add(cutShown(SK.pick + 0.5), "swapB", 0.5, "Stack: Photos swaps to the front", { v: "start", x: SK.pick + 0.5, fam: "tabs" });
click(SK.toBar, "Stack: style button back");
at(SK.toBar + 0.5 + DUR.STEP / 2, slide(), 0.9, "Stack: pills slide back into tab bars", { fam: "slides" });

// ---------------------------------------------------------------- 0:18 Switch

/**
 * The Switch chapter's opening beat (switch.tsx INTRO, stack.tsx introGlow): on the apex the right stack's
 * tabs light one after another, 3 T apart (kit.tsx ripple, each over 3 T): a run of blips on its half-lit frames,
 * up the pentatonic from F#5 (the bar's bass is B: no A# on the downbeat itself).
 */
{
  const RUN = ["blipFs5", "blipGs5", "blipCs6", "blipDs6", "blipFs6", "blipGs6"] as const;
  for (let i = 0; i < RIGHT2.length; i++) add(visible(INTRO_SWITCH.from + i * 3, 3), RUN[i % RUN.length], 0.4, `Switch intro: tab ${i + 1} of the right stack ripples`, { v: "start", fam: "tabs" });
}
WK.clicks.forEach((k, i) => {
  click(k, `Switch: tab click ${i + 1}`);
  // The tab switch is instant (kit.tsx: the chosen window is in front from the frame after the press): a
  // tuned swap on that frame, not a reveal's lift.
  add(cutShown(k + 0.5), (["swapA", "swapB", "swapC"] as const)[i % 3], 0.5, `Switch: window ${i + 1} swaps to the front`, { v: "start", x: k + 0.5, fam: "tabs" });
});
// The stack turns in depth (switch.tsx deckAt: IO from tilt to deck): an airy reveal centred on its fastest point.
at((WK.tilt + WK.deck) / 2, "bloomB", 0.45, "Switch: the stack fans out");
// One card flip per step, its centre on the step's fastest point (IO over STEP from k + 0.5).
STEPS.forEach(([k, dir], i) => at(k + 0.5 + DUR.STEP / 2, dir > 0 ? flipUp() : flipDown(), 0.8, `Switch: card flip ${i + 1} (${dir > 0 ? "next" : "previous"})`, { fam: "flips" }));
// The deck closes up over (flatEnd - flat), 1.1 s on IO: a swell as long as the motion, centred on its fastest point.
at((WK.flat + WK.flatEnd) / 2, (WK.flatEnd - WK.flat) / TPS > 0.85 ? "pass100a" : "pass070a", 0.7, "Switch: the stack closes up", { fam: "carry" });
add(cutShown(WK.picker + 0.5), "pickerT1", 0.7, "Switch: the picker opens (the tab bar numbers its tabs)", { v: "start", x: WK.picker + 0.5, fam: "chips" });
add(cutShown(WK.choose + 0.5), "pickerT2", 0.45, "Switch: Return: the chosen window is in front", { v: "start", x: WK.choose + 0.5, fam: "tabs" });

// ---------------------------------------------------------------- 0:28 Shape

/**
 * shape.tsx: three layout changes, each from the menu bar item's Layout menu: the item clicked on
 * LAYOUT_MENU.open (the menu opens on the next frame), the layout clicked on LAYOUT_MENU.choose; every window then
 * travels from the frame after that click on one curve (IO over TRAVEL), the leaving window with the stacks, so
 * they all come to rest on one frame: one landing each (no trailing windows). The travels are tonal arches (kit v4
 * camPan2a/b/c: related, not the same cloud), the landings a figure of tocks rising, the return to the first layout
 * settling back down to D#4.
 */
const LAND_FIG = ["tockFs4", "tockDs5", "tockDs4"] as const;
LAYOUT_MENU.open.forEach((o, c) => {
  const k = LAYOUT_MENU.choose[c];
  click(o, `Shape: menu bar item, Layout menu ${c + 1}`);
  // shape.tsx layoutMenu: shown from cutAt(open + 0.5), fading in over 6 T (IO): the blip on its first visible frame.
  add(firstSeen((Math.round((o + 0.5) / F - 0.5) + 0.5) * F, 6, IO), "blipFs5", 0.3, `Shape: the Layout menu opens (${c + 1})`, { v: "start", x: o + 0.5, fam: "chips" });
  click(k, `Shape: layout ${c + 1} chosen`);
  const go0 = k + 0.5;
  at(go0 + DUR.TRAVEL / 2, (["camPan2a", "camPan2b", "camPan2c"] as const)[c % 3], 0.22, `Shape: the windows travel to layout ${c + 1}`, { fam: "carry" });
  const box = c < LAYOUT_RECTS.length ? macBox(go0 + DUR.TRAVEL + 2, LAYOUT_RECTS[c]) : macBox(go0 + DUR.TRAVEL + 2, WR);
  landing(eased(IO, go0, DUR.TRAVEL), go0, LAND_FIG[c % LAND_FIG.length], 0.7, `Shape: every window at rest in layout ${c + 1}`, box, { fam: "landings" });
});
void LAND_HITS;
void LAND_RECTS;
press(HK.press, HK.release, "Shape: drag the seam");
for (const [a, b, s] of [
  [HK.press, (HK.press + HK.release) / 2, "pass070a"],
  [(HK.press + HK.release) / 2, HK.release, "pass070b"],
] as const) {
  const run = runOf(shapePointer, a, b);
  // Set by hand: in the B section the hats are out, so a best-band level would turn these down to nothing.
  if (run.from >= 0) at(fastest(shapePointer, run.from, run.to), s, 0.24, "Shape: seam dragged, both windows resize");
}
click(HK.menu, "Shape: tab menu");
at(HK.menu + 0.5 + 3, caption(), 1.6, "Shape: menu opens", { fam: "air" });
click(HK.split, "Shape: Split Below");
// The sheet slides down into the lower half (IO over STEP from split + 0.5): a slide, then its seat at rest.
at(HK.split + 0.5 + DUR.STEP / 2, slide(), 0.8, "Shape: the sheet slides into the lower half", { fam: "slides" });
landing(eased(IO, HK.split + 0.5, DUR.STEP), HK.split + 0.5, snap(), 0.65, "Shape: the sheet is seated in the new zone", macBox(HK.split + DUR.STEP + 3, RL), { fam: "landings" });

// ---------------------------------------------------------------- 0:39 Move

{
  const f = restFrame(eased(OUT, MK.open, OPEN.dur), MK.open);
  add(f * F, "openTDs5", 0.65, "Move: a free window opens, seated at rest", { v: "arrive", restF: f, fam: "opens" });
}
press(MK.grab, MK.drop, "Move: drag from anywhere");
start(MK.grab, lift(), 0.5, "Move: window lifts", { fam: "lifts" });
{
  const run = runOf(movePointer, MK.grab, MK.drop);
  at(fastest(movePointer, run.from, run.to), "camPan3b", 0.3, "Move: window carried left", { fam: "carry" });
  // Set down where it is: the window follows the pointer exactly, so it is at rest when the pointer is.
  const p0 = movePointer(run.from);
  const p1 = movePointer(run.to + 1);
  const d = Math.hypot(p1.x - p0.x, p1.y - p0.y);
  landing((t) => 1 - Math.hypot(movePointer(t).x - p1.x, movePointer(t).y - p1.y) / d, run.from, tap(), 0.4, "Move: window set down (no zone)", undefined, { fam: "touch" });
}
press(MK.rgrab, MK.rdrop, "Move: right-drag to resize");
{
  const run = runOf(movePointer, MK.rgrab, MK.rdrop);
  at(fastest(movePointer, run.from, run.to), "slide040a", 0.6, "Move: window grows", { fam: "slides" });
}

// ---------------------------------------------------------------- 0:43 the break and the second display

// The band stops on 25:3: weight drops out from under the picture (the low end is free here).
// A real low-end impact (the 808 is silent here: the music's sub is under -100 dBFS from 25:3 to the
// pickups), tuned to F# (the break's chord rings on F#, A#, C#).
at(bb(25, 3), "boomFs1", 0.33, "break: the floor drops as the band stops (25:3): a boom to F#1", { v: "music" });
// The silence is left nearly empty: the camera's pull-out swell (MOVES), then one long reverse swell that
// rises out of it and stops on the pickups (26:3), where the camera sets off for the second display.
// The silence's one element is tonal, not a noise wash: the break's own chord as a reversed bell.
at(bb(26, 3), "reverseBell180", 0.3, "break: the break chord, reversed, rising through the silence into the pickups (26:3)", { v: "music" });
// The band's return (27:1): the windows travel into their zones (shape.tsx SNAPS, IO over 12 T), one per beat.
SNAPS.forEach((k, i) => at(k - SNAP_TRAVEL / 2, (["camPan2a", "camPan2c", "camPan2b"] as const)[i % 3], 0.22, `second display: window ${i + 1} travels into its column`, { fam: "carry" }));
SNAPS.forEach((k, i) => landing(eased(IO, k - SNAP_TRAVEL, SNAP_TRAVEL), k - SNAP_TRAVEL, i === 0 ? "stackLand1" : snap(), i === 0 ? 0.6 : 0.75, `second display: window ${i + 1} snaps on 27:${i + 1}`, studioBox(k + 2, SNAP_RECTS[i]), i === 0 ? {} : { fam: "landings" }));

// ---------------------------------------------------------------- 0:47 touch

at(UK.style + 1 + DUR.STEP / 2, slide(), 0.7, "touch: tab bars slide into pills", { fam: "slides" });
/**
 * The fingertip meets the glass over the last part of its approach (touch.tsx `fingerDown`: it flattens and
 * darkens before the touch's key time): the tap sounds on the first frame of that contact.
 */
const contactAt = (k: number) => {
  for (let t = k - 6; t <= k; t += 0.05) if (fingerDown(t) > 0) return t;
  return k;
};
start(contactAt(UK.tap1), tap(), 0.85, "touch: tap on the pill", { fam: "touch" });
start(UK.tap1 + 0.5, lift(), 0.4, "touch: pill expands", { fam: "lifts" });
start(contactAt(UK.tap2), tap(), 0.85, "touch: tap on an app", { fam: "touch" });
// Notes swaps to the front at once (touch.tsx: no reveal): a tuned swap on the answering frame.
add(cutShown(UK.tap2), "swapC", 0.45, "touch: Notes swaps to the front", { v: "start", x: UK.tap2, fam: "tabs" });
start(contactAt(UK.press), tap(), 0.85, "touch: finger down on an app", { fam: "touch" });
start(UK.lift, lift(), 0.5, "touch: app lifts out of the pill", { fam: "lifts" });
{
  const run = runOf(tipAt, UK.lift, UK.drop);
  if (run.from >= 0) start(run.from, "drag060", 0.8, "touch: drag on glass", { fam: "touch" });
}
start(UK.drop, lift(), 0.5, "touch: the app grows into the lower zone", { fam: "lifts" });
landing(eased(OUT, UK.drop, DUR.LAND), UK.drop, snap(), 0.8, "touch: app snaps into the lower zone", macBox(UK.drop + DUR.LAND + 2, RL), { fam: "landings" });
at(UK.shrink + DUR.STEP / 2, slide(), 0.6, "touch: pill collapses", { fam: "slides" });

// ---------------------------------------------------------------- 0:53 the end card

// The outro's downbeat (31:1): the camera sets off down to the floor (its swell, MOVES) and the music
// carries the downbeat. The weight goes where something lands: the mark rides up with the floor, its
// panes sliding together, and lands complete with the camera (end.tsx: PANES, markLand = END_MOVE.to).
// The mark rides in with the floor from E.markEnter (end.tsx: its panes slide together until it lands with
// the camera, E.markLand): a reverse swell that rises with it and stops as it lands, and the end hit there.
// By rule 2 the end hit came 28 ms before the mark's last visible motion (its slide follows the camera's
// slow ease, so 99.5 % of the travel is still 1-2 px short): here the mark is at rest when the camera's remaining
// travel is under 0.05 % (well under a pixel), which with the grid snap puts the hit on 31:4, where it stops.
const markHit = landing(eased(easeInOut, END_MOVE.from, END_MOVE.to - END_MOVE.from), END_MOVE.from, "endHit", 0.38, "end card: the mark lands complete with the camera", undefined, { duck: true }, 0.9995);
// The low end the outro leaves free (its sub is 11 dB under the drop's at 31:4 and gone by 32:3): a boom to
// B1 under the end hit, the outro's chord root.
at(markHit, "boomB1", 0.25, "end card: a low boom (B1) under the mark's landing", { v: "arrive" });
at(markHit, "reverse060", 0.15, "end card: the mark rides in, its panes sliding together (stops as it lands)", { v: "swell" });
// The waiting tab swings out from behind the mark as it lands (end.tsx: swing over 12 T from markLand - 2): a soft
// settle when it is at rest.
landing(eased(easeInOut, E.markLand - 2, 12), E.markLand - 2, "settleB4", 0.2, "end card: the mark's waiting tab swings out and settles");
void E.markEnter;
// The wordmark slides out from behind the mark (end.tsx: the mark steps left over 15 T from E.word while the
// letters slide out, 1.3 T apart, 13 T each): one slide centred where the two motions overlap most.
at(E.word + 10, "slide040a", 0.9, "end card: wordmark slides out", { fam: "slides" });
// The tagline's entrance (24 frames, fade on the film's curve): air centred in its fade. No air for the
// address and the credit (the end's caption breaths measured -24 dBFS: inaudible, so only clutter).
at(E.tag + 5, caption(), 1.4, "end card: tagline", { fam: "air" });
// The button: on its key time the pop came 47 ms before the button's first visible frame. Its entrance is the captions'
// (end.tsx enter: opacity on the film's curve over 24 frames): the pop sounds on the first frame it is visibly there.
const ENTER_T = 24 * F;
add(firstSeen(E.cta, ENTER_T, easeInOut, 0.015), chip(), 0.5, "end card: the button appears (first visible frame)", { v: "start", x: E.cta, fam: "chips" });
click(E.click, "end card: click on the button", 0.8);
// The answer (no ripple): the address under the button turns to the accent and is underlined from its middle
// out (end.tsx: from E.swap over 14 T on the curve): a rising pair of blips on its first visibly changed frame.
add(firstSeen(E.swap, 14, easeInOut), "swapA", 0.5, "end card: the address answers the click (accent, underline)", { v: "start", x: E.swap, fam: "tabs" });
// The last second: a soft bell of the outro's chord with the music's last hit (33:4), ringing out into the
// film's end (the mix fades its last 0.25 s), so the film resolves instead of stopping in silence.
add(bb(33, 4), "endBell", 0.12, "the last hit of the outro (33:4): the bell rings out to the end", { v: "music", duck: false });

// ---------------------------------------------------------------- the list

export const CUES: Cue[] = cues.filter((c) => c.t >= 0 && c.t < T.stop).sort((a, b) => a.t - b.t);

/**
 * The music's low-pass (`music_lowpass` in the exported list): [t in T, Hz]. The intro is held dark so the drop
 * opens it; the stop hit on 2:1 lets a little more through; the filter opens fully just before the push.
 */
export const MUSIC_LOWPASS: [number, number][] = [
  [0, 900],
  [bb(2, 1) - 1.5, 900],
  [bb(2, 1) - 0.2, 2200],
  [bb(2, 4.5) - 1.2, 2200],
  [bb(2, 4.5) - 0.3, 20000],
];

for (const c of CUES) if (!(c.s in STUDIO_SFX)) throw new Error(`cues.ts: unknown effect ${c.s}`);
