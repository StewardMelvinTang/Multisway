import { BEAT, FRAME, HALF, T, TPS, bar, bb } from "./timeline";
import { CHAPTERS, type ChapterItem } from "./timeline";
import { FH, FW, WORLD, deviceOf, rectToFrame, screenOf, union, type Cam, type Rect } from "./world";

// The studio cut's one camera and the captions that ride with it: the choreography lives here and
// only here. A pure module (no React, no Remotion): the checks sample `camAt` at 240 Hz.
//
// ---------------------------------------------------------------- shot list
//
// Times are bar:beat (beats from 1; .5 is the "and"). Durations in half-beats (HB, 7.5 T, 13.24
// frames at 60 fps): 2 HB = 26 f (0.44 s), 3 HB = 40 f (0.66 s), 4 HB = 53 f (0.88 s), 6 HB = 79 f.
// Framings (computed below from world.json):
// - demo: the whole lit screen, as large as it can be with the caption above the lid (1460 px wide);
//   every whole-screen action plays here, and the hint chips sit over the screen's bottom edge.
// - immersive: the screen fills the frame's width, its top edge on the frame's top: the top 90 % of
//   the screen at 1.31 x demo. No caption and no chip. Used only where the whole action (source,
//   target, pointer, every edge that changes) lies inside the frame's 5 % safe area at this framing
//   (checked frame by frame).
// - breath: the chapter changes' apex, demo / BREATH_DEPTH about the screen's centre (a breath, not a
//   lurch: `wide`, 0.66 x demo, was too far).
// - open, wide (the opening), duo (both displays), end (clean studio left of the devices).
//
// | #  | In     | Out    | Framing          | Move                        | Dur   | Caption                                | Screen during the move / why             |
// |----|--------|--------|------------------|-----------------------------|-------|----------------------------------------|------------------------------------------|
// | 1  | 1:1    | 2:1    | open             | rest (fade from black)      | 119 f | none                                   | the pile builds, each window opaque from |
// |    |        |        |                  |                             |       |                                        | its first frame (open.tsx windowOpen)    |
// | 2  | 2:1    | 2:2.5  | open -> wide     | pull-out (stop hit)         | 3 HB  | question drops in, lands before camera |                                          |
// | 3  | 2:2.5  | 2:4    | wide             | rest                        | 26 f  | question                               |                                          |
// | 4  | 2:4    | 3:1    | wide -> demo     | push                        | 2 HB  | question out up; title rises, lands 3:1| the pile launches with the push, fastest |
// |    |        |        |                  |                             |       |                                        | on the 808 (2:4.5), lands on 3:1         |
// | 5  | 3:1    | 3:2.5  | demo             | rest                        | 40 f  | title                                  | the two stacks, settled                  |
// | 6  | 3:2.5  | 3:4    | demo -> immersive| push                        | 3 HB  | title out up (gone by 40 %)            | the tab bars come up to full width       |
// | 7  | 3:4    | 4:3.5  | immersive        | rest (1.54 s)               | 93 f  | none                                   | from 4:1 each tab lights up, one per     |
// |    |        |        |                  |                             |       |                                        | sixteenth: nine windows, two stacks      |
// | 8  | 4:3.5  | 5:1    | immersive -> demo| pull-out                    | 3 HB  | Stack drops in late, lands with camera | the lit tabs let go                      |
// | 9  | 5:1    | 10:3   | demo             | rest                        | 609 f | Stack                                  | (Stack chapter; its immersive candidates |
// |    |        |        |                  |                             |       |                                        | failed the check, see IMMERSIVE_CHECK)   |
// | 10 | 10:3   | 11:1   | demo -> breath   | pull-out (breath out)       | 4 HB  | Stack out down; Switch drops in from   | the apex: the scene's chapter intro beat |
// |    |        |        |                  |                             |       | 50 % of the move, lands on the apex    | (keyed from T.switch)                    |
// | 11 | 11:1   | 11:2.5 | breath -> demo   | push (breath in)            | 3 HB  | Switch                                 |                                          |
// | 12 | 16:3   | 17:2.5 | as 10-11         | breath out and in           | 4+3 HB| Switch out down; Shape in late         | intro beat keyed from T.shape            |
// | 13 | 22:3   | 23:2.5 | as 10-11         | breath out and in           | 4+3 HB| Shape out down; Move in late           | intro beat keyed from T.move             |
// | 14 | 25:3   | 26:1   | demo -> breath   | pull-out (as 10)            | 4 HB  | Move stays                             | silence from 25:3                        |
// | 15 | 26:1   | 26:3   | breath           | rest, through the silence   | 53 f  | Move                                   |                                          |
// | 16 | 26:3   | 27:1   | breath -> duo    | pull-out and pan right      | 4 HB  | Move out down; Each display drops in   | the Studio Display sweeps in             |
// | 17 | 27:1   | 27:4.5 | duo              | rest                        | 93 f  | Each display                           | windows snap 27:1, 27:2, 27:3; the done  |
// |    |        |        |                  |                             |       |                                        | state holds 40 f (0.66 s)                |
// | 18 | 27:4.5 | 28:2.5 | duo -> immersive | push from far (x4.6 in      | 4 HB  | Each display out up fast (gone by 30 %)| the finger comes in (scene)              |
// |    |        |        |                  | 53 f: at                    |       |                                        |                                          |
// |    |        |        |                  | 3 HB the far display's text |       |                                        |                                          |
// |    |        |        |                  | stepped at 135 px/f)        |       |                                        |                                          |
// | 19 | 28:2.5 | 29:1.5 | immersive        | rest (1.32 s; the press at  | 79 f  | none                                   | two taps on the pills, full width        |
// |    |        |        |                  | u + 90 fixes its end)       |       |                                        |                                          |
// | 20 | 29:1.5 | 29:2.5 | immersive -> demo| pull-out                    | 2 HB  | Tap and drag drops in late             | the finger in the air, between touches   |
// | 21 | 29:2.5 | 31:1   | demo             | rest                        | 205 f | Tap and drag                           | the drag into the lower zone             |
// | 22 | 31:1   | 31:4   | demo -> end      | pull-out and pan left onto  | 6 HB  | Tap and drag out right (with the image)| the devices leave right at an eased      |
// |    |        |        |                  | the clean studio            |       |                                        | speed; the mark, set on the studio, comes|
// |    |        |        |                  |                             |       |                                        | in from the left while they are in frame |
// | 23 | 31:4   | end    | end              | rest                        | 263 f | end card builds on the half-beats      |                                          |
//
// Immersive candidates that were checked and NOT used (IMMERSIVE_CHECK below has the numbers):
// - Stack, tab drag (12-13 s): its target is the whole left zone and the chat window grows to the
//   zone's full height; their lower 10 % is in the hidden strip.
// - Stack, tab bar to pill and the pill click (14-17 s): both style buttons sit at the screen's right
//   end (desk x 1421 and 1390), 1895 and 1853 px at full width, outside the safe area (1824); the
//   morph starts 0.5 T after that click, so no move fits between. The pick alone would be a 0.66 s visit.
// - Switch, tab clicks (19-20.5 s): the pointer is already travelling to the first tab when the
//   chapter's breath lands (w + 22.5); a push would have to follow the breath with no rest.
// - Switch, picker (25-27 s): driven by the keyboard, and its keys are only shown by the hint chips,
//   which do not show while immersed: the action's source would be hidden.
//
// Repeated moves are identical: the three chapter breaths (10-13) share framings, durations and
// caption timing to the frame, and the break's pull-out (14) is their out half.
//
// Grammar:
// - The camera rests at each key and moves between keys on one curve, cubic-bezier(0.42, 0, 0.58, 1).
// - A push-in (the frame gets narrower) eases the scale, px per mm. A pull-out eases the frame's
//   width, which is the camera's distance. A pan at one scale eases the position.
// - When a move pans and zooms at once, the frame's offset is interpolated by the same fraction as
//   the scale, so a world point's frame position is linear in the scale: every point travels a
//   straight line across the frame and the subject does not swing.
// - Rests are still. Every move starts and ends on the half-beat grid. No pointer press or finger
//   touch while the camera moves.
//
// Framings are computed from world.json (screens and device bounds), never from fixed numbers, so a
// new world file re-frames the film by itself.

export { T };

/** The caption type size (px), the same for every sentence and the title (kit.tsx, open.tsx). */
export const CAPTION_PX = 64;
/**
 * The caption line (frame px): the line box's centre, how far the ink reaches above and below it
 * (measured on 64 px stills: ascenders 25 px above the line's centre, descenders 35 below) and
 * half the widest sentence's ink ("Tap and drag on a touchscreen Mac.", 981 px at 64 px).
 * The ink's top sits CAP_HEADROOM below the 5 % safe line, so a sentence that drops in from above
 * (CAPTION_TRAVEL.in) is inside the safe area from the frame where it is 5 % opaque.
 */
const CAP_HEADROOM = 16;
const INK = { up: 0.39 * CAPTION_PX, down: 0.553 * CAPTION_PX };
export const CAPTION_LINE = { y: Math.round(54 + CAP_HEADROOM + INK.up), inkUp: INK.up, inkDown: INK.down, halfWidth: Math.ceil((981 * CAPTION_PX) / 64 / 2) };

/**
 * The demo framing, from what has to fit (frame px): the caption's ink, `lidGap` to the lid's top
 * edge, the lid's top border, the whole lit screen, and `bottom` px of the lid's lower bezel under it.
 * The scale follows. The hint chips sit over the screen's bottom edge (HINT_Y).
 */
const DEMO_FIT = { lidGap: 12, bottom: 4 };
/** The hint chip's height (frame px). */
export const HINT_H = 50;
/** The apex of a chapter breath: the demo's scale divided by this, about the screen's centre. */
export const BREATH_DEPTH = 1.28;
/**
 * The immersive framing: the MacBook's lit screen exactly as wide as the frame, its top edge on the
 * frame's top edge (`overscan` widens it by that share, cropping equally left and right).
 */
export const IMMERSIVE_FIT = { overscan: 0 };
/**
 * The opening framing: the MacBook's lit screen this many px tall, centred, so the lid's bezel, its
 * rounded corners and the camera housing frame the picture from the first frame (a hint of the device,
 * not a full-frame desktop). `null`: the old full-frame opening (screen width-filled, 1 % overscan).
 */
const OPEN_SCREEN_H: number | null = 1000;
/** The both-displays framing: side margins (px) and where the pair's top sits (px below the frame's top). */
const DUO_FIT = { side: 150, top: 212 };
/**
 * The end card's backdrop: clean studio to the left of the MacBook, clear of every regional plate's
 * feathered border (they differ from the whole-world plate by a level or two), `width` mm wide.
 */
const END_FIT = { clear: 24, width: 620 };

/** A camera with `s` px per mm that puts world point (wx, wy) at frame point (px, py). */
function place(s: number, wx: number, wy: number, px: number, py: number): Cam {
  return { w: FW / s, cx: wx + (FW / 2 - px) / s, cy: wy + (FH / 2 - py) / s };
}

/** Keeps the frame inside the world: a camera never shows past the plate's edge. */
function inside(c: Cam): Cam {
  const w = Math.min(c.w, WORLD.size.w, (WORLD.size.h * FW) / FH);
  const h = (w * FH) / FW;
  const clamp = (v: number, a: number, b: number) => Math.min(b, Math.max(a, v));
  return { w, cx: clamp(c.cx, w / 2, WORLD.size.w - w / 2), cy: clamp(c.cy, h / 2, WORLD.size.h - h / 2) };
}

const mid = (r: Rect) => ({ x: r.x + r.w / 2, y: r.y + r.h / 2 });

function framings() {
  const mac = screenOf("macbook").rect;
  const macDev = deviceOf("macbook");
  const studioDev = deviceOf("studio");
  const both = union(macDev, studioDev);

  // The opening: the MacBook's screen nearly fills the frame with its bezel showing (OPEN_SCREEN_H),
  // or, with `null`, fills it (width-filled, a 1 % overscan so no bezel shows).
  const open = place(OPEN_SCREEN_H ? OPEN_SCREEN_H / mac.h : FW / (mac.w * 0.99), mid(mac).x, mid(mac).y, FW / 2, FH / 2);

  // The MacBook alone, top at y 200 and bottom at y 1000, so the line above it has room. Never so
  // wide that the Studio Display shows at the right edge.
  let sWide = 800 / macDev.h;
  sWide = Math.max(sWide, FW / 2 / (studioDev.x - 15 - mid(macDev).x));
  const wide = place(sWide, mid(macDev).x, macDev.y, FW / 2, 200);

  // The demo: the caption's ink, the gap, the lid's top edge; the lit screen's bottom DEMO_FIT.bottom
  // px above the frame's bottom; the screen centred across the frame.
  const lidTop = CAPTION_LINE.y + CAPTION_LINE.inkDown + DEMO_FIT.lidGap;
  const sDemo = (FH - DEMO_FIT.bottom - lidTop) / (mac.y + mac.h - macDev.y);
  const demo = place(sDemo, mid(mac).x, macDev.y, FW / 2, lidTop);

  // The breath's apex: the demo pulled back by BREATH_DEPTH about the screen's centre.
  const demoMid = (mid(mac).y - macDev.y) * sDemo + lidTop;
  const breath = place(sDemo / BREATH_DEPTH, mid(mac).x, mid(mac).y, FW / 2, demoMid);

  // Immersive: the lit screen as wide as the frame (plus overscan), its top edge on the frame's top.
  const sImm = (FW * (1 + IMMERSIVE_FIT.overscan)) / mac.w;
  const immersive = place(sImm, mid(mac).x, mac.y, FW / 2, 0);

  // Both devices as one group, centred across the frame with DUO_FIT.side px either side, the pair's
  // top (the Studio Display's) DUO_FIT.top px down, under the centred caption.
  const sDuo = (FW - 2 * DUO_FIT.side) / both.w;
  const duo = place(sDuo, mid(both).x, both.y, FW / 2, DUO_FIT.top);

  // The end card: clean studio left of every device and every regional plate, at the MacBook's height.
  const plateLeft = Math.min(...WORLD.plates.filter((p) => p.rect.w < WORLD.size.w).map((p) => p.rect.x));
  const endRight = Math.min(plateLeft, macDev.x) - END_FIT.clear;
  const endW = Math.min(END_FIT.width, endRight);
  const end = place(FW / endW, endRight - endW / 2, mid(macDev).y, FW / 2, FH / 2);

  return {
    open: inside(open),
    wide: inside(wide),
    demo: inside(demo),
    breath: inside(breath),
    immersive: inside(immersive),
    duo: inside(duo),
    end: inside(end),
  };
}

export const FRAMING = framings();
export type FramingName = keyof typeof FRAMING;

/** Half-beats in T. */
const HB = HALF;

/** The drop's push: from the wide framing into the demo, landing on 3:1 with the windows. */
export const DROP_PUSH = { from: bb(2, 4), to: bb(3, 1) };
/** The drop (3:1): the camera, the windows and the title all land on it. */
export const TITLE_LAND = bb(3, 1);
/** The move to the end card: from the outro's downbeat, 6 half-beats. */
export const END_MOVE = { from: bb(31, 1), to: bb(31, 1) + 6 * HALF };
/** A chapter change: out for `out` half-beats to the apex on the chapter's downbeat, in for `in`. */
export const BREATH = { out: 4, in: 3 };
/**
 * The immersive visits: each a push in (`in`) and a pull-out back to the demo (`out`), [from, to] in T.
 * "tabs": after the drop, onto the two tab bars while every tab lights up (open.tsx TAB_LIGHTS).
 * "touch": from the two displays straight into the MacBook's interface for the taps on the pills.
 */
export const IMMERSE = {
  tabs: { in: { from: bb(3, 2.5), to: bb(3, 4) }, out: { from: bb(4, 3.5), to: bb(5, 1) } },
  touch: { in: { from: bb(27, 4.5), to: bb(28, 2.5) }, out: { from: bb(29, 1.5), to: bb(29, 2.5) } },
};

/** Camera keys: [t in T, framing]. The camera rests on a key and moves to the next one. */
export const KEYS: [number, FramingName][] = [
  [0, "open"],
  // 1-4. The pile builds on the screen; on the stop hit the camera pulls out to the MacBook and the
  // question comes in. On the beat before the drop the camera pushes in and the pile flies with it,
  // fastest on the 808's push (2:4.5); camera and windows land together on the drop (3:1).
  [bb(2, 1), "open"],
  [bb(2, 1) + 3 * HB, "wide"],
  [DROP_PUSH.from, "wide"],
  [DROP_PUSH.to, "demo"],
  // 5-8. The title holds, then the camera goes in onto the two tab bars while the tabs light up, and
  // comes back out for Stack on bar 5.
  [IMMERSE.tabs.in.from, "demo"],
  [IMMERSE.tabs.in.to, "immersive"],
  [IMMERSE.tabs.out.from, "immersive"],
  [IMMERSE.tabs.out.to, "demo"],
  // 10-13. Each chapter change is one breath: out from beat 3 of the bar before (the old sentence
  // leaves, the new one drops in), the apex on the chapter's downbeat, where the screens hand over
  // and the scene's intro beat plays, and straight back in.
  ...[11, 17, 23].flatMap((n): [number, FramingName][] => [
    [bb(n - 1, 3), "demo"],
    [bb(n, 1), "breath"],
    [bb(n, 1) + BREATH.in * HB, "demo"],
  ]),
  // 14-17. The break: out as the silence starts (the breath's out half), still through it, then out
  // and right to both devices on the pickup kicks, landing as the band returns.
  [bb(25, 3), "demo"],
  [bb(25, 3) + BREATH.out * HB, "breath"],
  [bb(26, 3), "breath"],
  [bb(27, 1), "duo"],
  // 18-21. The finished second display holds; then straight into the MacBook's interface for the
  // taps, and out to the demo for the drag.
  [IMMERSE.touch.in.from, "duo"],
  [IMMERSE.touch.in.to, "immersive"],
  [IMMERSE.touch.out.from, "immersive"],
  [IMMERSE.touch.out.to, "demo"],
  // 22. Out and left onto the clean studio from the outro's downbeat (31:1).
  [END_MOVE.from, "demo"],
  [END_MOVE.to, "end"],
];

/** cubic-bezier(0.42, 0, 0.58, 1), the one curve for everything that travels. */
export function easeInOut(x: number): number {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  const x1 = 0.42;
  const x2 = 0.58;
  const cx = 3 * x1;
  const bx = 3 * (x2 - x1) - cx;
  const ax = 1 - cx - bx;
  // y1 = 0, y2 = 1
  const cy = 0;
  const by = 3;
  const ay = -2;
  // Newton on x(u) = x, then bisection as a fallback.
  let u = x;
  for (let i = 0; i < 8; i++) {
    const fx = ((ax * u + bx) * u + cx) * u - x;
    const d = (3 * ax * u + 2 * bx) * u + cx;
    if (Math.abs(fx) < 1e-12) break;
    if (Math.abs(d) < 1e-9) break;
    u -= fx / d;
  }
  if (u < 0 || u > 1 || Math.abs(((ax * u + bx) * u + cx) * u - x) > 1e-9) {
    let lo = 0;
    let hi = 1;
    u = x;
    for (let i = 0; i < 60; i++) {
      const v = ((ax * u + bx) * u + cx) * u;
      if (v < x) lo = u;
      else hi = u;
      u = (lo + hi) / 2;
    }
  }
  return ((ay * u + by) * u + cy) * u;
}

/** The first half of the curve, stretched to 0..1: starts at rest and leaves at full speed. */
export const easeIn = (x: number) => 2 * easeInOut(Math.min(1, Math.max(0, x)) / 2);
/** The second half of the curve, stretched to 0..1: arrives at full speed and comes to rest. */
export const easeOut = (x: number) => 2 * easeInOut(0.5 + Math.min(1, Math.max(0, x)) / 2) - 1;

/** The camera between two framings at progress p (0..1, before easing). */
export function between(a: Cam, b: Cam, p: number): Cam {
  const e = easeInOut(p);
  const sA = FW / a.w;
  const sB = FW / b.w;
  // Frame offsets: frame x = world x * s + o.
  const oxA = FW / 2 - a.cx * sA;
  const oyA = FH / 2 - a.cy * sA;
  const oxB = FW / 2 - b.cx * sB;
  const oyB = FH / 2 - b.cy * sB;
  let s: number;
  let q: number;
  if (Math.abs(sB - sA) < 1e-9 * sA) {
    s = sA;
    q = e;
  } else {
    // A push eases the scale; a pull-out eases the distance (the frame's width).
    s = sB > sA ? sA + (sB - sA) * e : 1 / (1 / sA + (1 / sB - 1 / sA) * e);
    q = (s - sA) / (sB - sA);
  }
  const ox = oxA + (oxB - oxA) * q;
  const oy = oyA + (oyB - oyA) * q;
  return { w: FW / s, cx: (FW / 2 - ox) / s, cy: (FH / 2 - oy) / s };
}

/** The camera at time t (T). */
export function camAt(t: number): Cam {
  if (t <= KEYS[0][0]) return FRAMING[KEYS[0][1]];
  for (let i = 0; i < KEYS.length - 1; i++) {
    const [t0, f0] = KEYS[i];
    const [t1, f1] = KEYS[i + 1];
    if (t < t1) {
      if (f0 === f1) return FRAMING[f0];
      return between(FRAMING[f0], FRAMING[f1], (t - t0) / (t1 - t0));
    }
  }
  return FRAMING[KEYS[KEYS.length - 1][1]];
}

/** The moves of the camera: [start, end] in T, for cues and the motion blur. */
export const MOVES: { from: number; to: number; a: FramingName; b: FramingName }[] = KEYS.slice(0, -1)
  .map(([t0, a], i) => ({ from: t0, to: KEYS[i + 1][0], a, b: KEYS[i + 1][1] }))
  .filter((m) => m.a !== m.b);

/** The move that starts at `t` (T). */
const moveAt = (t: number) => {
  const m = MOVES.find((x) => Math.abs(x.from - t) < 1e-6);
  if (!m) throw new Error(`camera.ts: no move starts at T ${t}`);
  return m;
};

// ---------------------------------------------------------------- captions

/**
 * One sentence on screen: when and how it comes in and goes out. Captions live in frame space and
 * never scale with the camera; they move the way the picture flows where they are,
 * one after the other (the new one starts once the old one has gone), never cross-faded in place.
 * - "top": centred above the display on the caption line. "side": left-aligned in two lines at the
 *   upper left, beside the Studio Display in the duo framing.
 * - in from "above" trails a pull-out (the picture flows down); in from "below" follows a push.
 * - out "up" leads a push, "down" leads a pull-out, "left" / "right" lead a pan the other way.
 * No caption while the camera is at the immersive framing: one leaves as the push starts and the
 * next arrives late in the pull-out.
 */
export type CaptionCue = {
  id: string;
  kind: "chapter" | "question" | "title";
  item: ChapterItem;
  layout: "top" | "side";
  in: { at: number; dur: number; from: "above" | "below" };
  out: { at: number; dur: number; to: "up" | "down" | "left" | "right" };
};

/** Caption timing, in output frames: the same numbers for every swap. */
export const CAP = {
  /** The old sentence leaves this long before the camera starts. */
  lead: 2,
  /** ... or this long before a fast push or a pan. */
  leadSide: 4,
  /** How long a sentence takes to leave: gone by 40 % of a 3 HB push. */
  out: 17,
  /** ... or this long, leading by `leadSide`, before a pan. */
  outFast: 13,
  /**
   * ... or, ahead of a push into the immersive framing (the device grows up into the caption's place
   * fast), leading by `leadImm` and gone in `outImm`.
   */
  leadImm: 5,
  outImm: 11,
  /** An entrance that is not tied to a move's end. */
  rise: 24,
  /** A sentence that trails a pull-out starts no earlier than this share of the move ... */
  trail: 0.34,
  /** ... and lands this many frames before the camera does. */
  landBefore: 4,
  /**
   * At a chapter change the new sentence comes in late: from this share of the breath's out move,
   * landing on the apex with the scene's intro beat.
   */
  late: 0.42,
};

/**
 * How far a sentence travels (px): coming in from above (`in`) or from below (`rise`), going out up
 * (`out`; limited by the headroom above the line) or down (`down`: the device moves away under it
 * during a pull-out), and sideways (`side`).
 */
export const CAPTION_TRAVEL = { in: 20, rise: 24, out: 20, down: 30, side: 64 };
/** The side caption's box in the duo framing (frame px): left column, above the MacBook. */
export const SIDE_BOX = { x: 110, y: 300, w: 760, h: 180 };

type Box = { x0: number; y0: number; x1: number; y1: number };
/** The whole path of a sentence coming in, from `from` to its rest, as one box (frame px). */
function entranceBox(layout: "top" | "side", from: "above" | "below"): Box {
  const travel = from === "above" ? CAPTION_TRAVEL.in : CAPTION_TRAVEL.rise;
  const r: Box =
    layout === "side"
      ? { x0: SIDE_BOX.x, x1: SIDE_BOX.x + SIDE_BOX.w, y0: SIDE_BOX.y, y1: SIDE_BOX.y + SIDE_BOX.h }
      : { x0: FW / 2 - CAPTION_LINE.halfWidth, x1: FW / 2 + CAPTION_LINE.halfWidth, y0: CAPTION_LINE.y - CAPTION_LINE.inkUp, y1: CAPTION_LINE.y + CAPTION_LINE.inkDown };
  return from === "above" ? { ...r, y0: r.y0 - travel } : { ...r, y1: r.y1 + travel };
}

/**
 * The earliest time in a move from which a sentence can come in without touching either device for
 * the rest of the move (CLEAR px apart): found from the camera, so it follows the framings.
 */
const CLEAR = 8;
function clearFrom(m: { from: number; to: number }, box: Box): number {
  const hits = (t: number) =>
    (["macbook", "studio"] as const).some((id) => {
      const d = rectToFrame(camAt(t), deviceOf(id));
      return !(d.x + d.w + CLEAR <= box.x0 || box.x1 + CLEAR <= d.x || d.y + d.h + CLEAR <= box.y0 || box.y1 + CLEAR <= d.y);
    });
  let clear = m.from;
  for (let t = m.from; t <= m.to; t += 0.05) if (hits(t)) clear = t + 0.05;
  return clear;
}

/** The second display's sentence: centred on one line like every other, or the side caption. */
export const DISPLAYS_LAYOUT: "top" | "side" = "top";

function captions(): CaptionCue[] {
  const F = FRAME;
  const list: CaptionCue[] = [];
  /** A pull-out whose sentence lands just before the camera does (the opening; the two displays). */
  const pull = (from: number, layout: "top" | "side" = "top") => {
    const m = moveAt(from);
    const outAt = m.from - CAP.lead * F;
    const inAt = Math.max(outAt + CAP.out * F, m.from + CAP.trail * (m.to - m.from), clearFrom(m, entranceBox(layout, "above")));
    return { outAt, inAt, inDur: m.to - CAP.landBefore * F - inAt };
  };
  /** A chapter breath's out move: the new sentence comes in late and lands on the apex. */
  const breath = (from: number) => {
    const m = moveAt(from);
    const outAt = m.from - CAP.lead * F;
    const inAt = Math.max(outAt + CAP.out * F, m.from + CAP.late * (m.to - m.from), clearFrom(m, entranceBox("top", "above")));
    return { outAt, inAt, inDur: m.to - inAt };
  };
  /** The pull-out from an immersive visit: the sentence starts a third in and takes CAP.rise (it may land after the camera). */
  const back = (from: number) => {
    const m = moveAt(from);
    const inAt = Math.max(m.from + CAP.trail * (m.to - m.from), clearFrom(m, entranceBox("top", "above")));
    return { inAt, inDur: CAP.rise * F };
  };
  /** A sentence leaving ahead of a pan ("pan") or a push into the immersive framing ("imm"). */
  const leave = (from: number, to: CaptionCue["out"]["to"], kind: "pan" | "imm"): CaptionCue["out"] =>
    kind === "pan" ? { at: from - CAP.leadSide * F, dur: CAP.outFast * F, to } : { at: from - CAP.leadImm * F, dur: CAP.outImm * F, to };
  const chapter = (id: string, item: keyof typeof CHAPTERS, layout: "top" | "side", inn: CaptionCue["in"], out: CaptionCue["out"]) =>
    list.push({ id, kind: "chapter", item: CHAPTERS[item], layout, in: inn, out });

  // The question trails the opening pull-out and leaves up as the drop's push starts; the title
  // rises in behind it and lands, complete, on the drop with the camera and the windows, holds, and
  // leaves up as the camera goes in onto the tab bars.
  const open = pull(bb(2, 1));
  const qOut = DROP_PUSH.from - CAP.lead * F;
  list.push({
    id: "question",
    kind: "question",
    item: { word: "", rest: "Where did that window go?" },
    layout: "top",
    in: { at: open.inAt, dur: open.inDur, from: "above" },
    out: { at: qOut, dur: CAP.out * F, to: "up" },
  });
  const titleIn = qOut + CAP.out * F;
  list.push({ id: "title", kind: "title", item: { word: "", rest: "This is Multisway." }, layout: "top", in: { at: titleIn, dur: TITLE_LAND - titleIn, from: "below" }, out: leave(IMMERSE.tabs.in.from, "up", "imm") });

  // Stack arrives late in the pull-out from the tab bars (bar 5).
  const stackIn = back(IMMERSE.tabs.out.from);
  // Chapter changes: the old sentence leaves down as the camera breathes out, the new one comes in
  // late and lands on the apex.
  const c11 = breath(bb(10, 3));
  const c17 = breath(bb(16, 3));
  const c23 = breath(bb(22, 3));
  chapter("stack", "stack", "top", { at: stackIn.inAt, dur: stackIn.inDur, from: "above" }, { at: c11.outAt, dur: CAP.out * F, to: "down" });
  chapter("switch", "switch", "top", { at: c11.inAt, dur: c11.inDur, from: "above" }, { at: c17.outAt, dur: CAP.out * F, to: "down" });
  chapter("shape", "shape", "top", { at: c17.inAt, dur: c17.inDur, from: "above" }, { at: c23.outAt, dur: CAP.out * F, to: "down" });

  // The displays: "Move" stays through the silence and leaves down on the pickups; "Each display"
  // comes in once the MacBook has passed under its place, lands before the camera, and leaves up fast
  // ahead of the push into the MacBook.
  const d = pull(bb(26, 3), DISPLAYS_LAYOUT);
  chapter("move", "move", "top", { at: c23.inAt, dur: c23.inDur, from: "above" }, { at: d.outAt, dur: CAP.out * F, to: "down" });
  chapter("displays", "displays", DISPLAYS_LAYOUT, { at: d.inAt, dur: d.inDur, from: "above" }, leave(IMMERSE.touch.in.from, "up", "imm"));

  // Touch: arrives late in the pull-out from the taps; leaves right with the devices as the camera
  // pans left to the end card.
  const touchIn = back(IMMERSE.touch.out.from);
  chapter("touch", "touch", "top", { at: touchIn.inAt, dur: touchIn.inDur, from: "above" }, leave(END_MOVE.from, "right", "pan"));
  return list;
}

export const CAPTIONS = captions();

// ---------------------------------------------------------------- hint chips

/** How long a hint chip takes to fade out (kit.tsx, `Hints`), T. */
const HINT_FADE = 10;
/** A chip shorter than this (T) after fitting is not shown at all. */
const HINT_MIN = 20;

/** The camera's rests on the demo framing, [from, to] in T: the only times a hint chip shows. */
export const DEMO_RESTS: [number, number][] = KEYS.slice(0, -1)
  .map(([t0, a], i): [number, number, boolean] => [t0, KEYS[i + 1][0], a === "demo" && KEYS[i + 1][1] === "demo"])
  .filter((r) => r[2])
  .map(([a, b]): [number, number] => [a, b]);

/**
 * A hint chip only shows while the camera rests on the demo framing (never while it moves, and never
 * at the immersive framing): one that would arrive during a move or an immersive visit waits for the
 * camera to come back to the demo; one that would still be up when the camera leaves the demo has
 * faded out `CAP.lead` frames before it moves. `shown` is false when nothing of it is left
 * (HINT_MIN): the film skips that chip.
 */
export function fitToRests<H extends { at: number; out: number }>(h: H): H & { shown: boolean } {
  const rest = DEMO_RESTS.find(([a, b]) => b > h.at && a < h.out);
  if (!rest) return { ...h, shown: false };
  const at = Math.max(h.at, rest[0]);
  const out = Math.min(h.out, rest[1] - HINT_FADE - CAP.lead * FRAME);
  return { ...h, at, out, shown: out - at >= HINT_MIN };
}

/**
 * The chips' centre line: over the bottom of the MacBook's lit screen in the demo framing, the chip's
 * lower edge on the 5 % safe line (y 1026). A chip whose own action passes under that place is moved
 * (HINT_PLACE).
 */
export const HINT_Y = FH - Math.round(FH * 0.05) - HINT_H / 2;
/**
 * Per-chip places (by label), frame px of the chip's centre, where the default (centred on HINT_Y)
 * would cover the action it describes.
 */
export const HINT_PLACE: Record<string, { x?: number; y?: number }> = {
  // Centred, it would lie over the lower zone the app is dragged into: over the left zone instead.
  "Drag an app to another zone.": { x: 460 },
  // Centred, it would lie over the right zone the window is dropped into: over the left zone, where
  // the drag starts, instead.
  "Hold Shift. Drop it on a zone.": { x: 520 },
  // Centred, its left end would lie over the left zone the tab is dragged into.
  "Drag a tab to another zone.": { x: 1300 },
  // Centred, it would cover the foot of the dividing line being dragged (desk x 576 to 770): over
  // the right-hand window instead.
  "One drag resizes both windows.": { x: 1300 },
};

// ---------------------------------------------------------------- measures

/**
 * The largest distance (frame px) any point of the frame travels between t0 and t1: the camera's
 * speed as the picture sees it. Checked at the frame's corners, where a zoom moves pixels most.
 */
export function travelPx(t0: number, t1: number): number {
  const a = camAt(t0);
  const b = camAt(t1);
  let max = 0;
  for (const [fx, fy] of [
    [0, 0],
    [FW, 0],
    [0, FH],
    [FW, FH],
    [FW / 2, FH / 2],
  ]) {
    const sA = FW / a.w;
    const wx = (fx - FW / 2) / sA + a.cx;
    const wy = (fy - FH / 2) / sA + a.cy;
    const sB = FW / b.w;
    const x = (wx - b.cx) * sB + FW / 2;
    const y = (wy - b.cy) * sB + FH / 2;
    max = Math.max(max, Math.hypot(x - fx, y - fy));
  }
  return max;
}

/** Camera speed at t in frame px per output frame (60 fps). */
export const camSpeed = (t: number) => travelPx(t - TPS / 120, t + TPS / 120);

/** For the checks: bar of a time. */
export const barOf = (t: number) => (t - bar(1)) / 60 + 1;

/** For the checks: the beat length in T. */
export const BEAT_T = BEAT;
