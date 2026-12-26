import React from "react";
import { AbsoluteFill } from "remotion";
import { FONT } from "../theme";
import {
  clamp,
  ease,
  lerp,
  S,
  spr,
  tween,
  type SpringCfg,
} from "../lib/motion";
import { STRIP, stackFrame, type Rect } from "../lib/layout";
import { APPS, type Kind } from "../stage/apps";
import { RealLook, useLook } from "../explore/real/look";
import { WINDOW_CORNER } from "../explore/real/mac";
import { DockIcon } from "./lockup";
import { Win } from "./win";
import { bezier, CAMERA_EASE, FULL, type ViewKey } from "./camera";
import { CAPTION, INK } from "./kit";
import { FlatLayers, Layer, MacbookInterface, type View } from "./Stage3D";
import { MACBOOK_DESK, SCENE_DESK, WORLDS } from "./worlds";
import { filmQuad, moveOf, moveSpeed, onStage, PlateMove } from "./plates";
import openMove from "../../public/studio/open8/move.json";
import { FRAME } from "./time";
import { TabBar } from "../stage/StackBars";
import { DEEP } from "../stage/appglass";
import { LEAVE, leaving, STACK_T } from "./grid";
import { bar } from "./timeline";

// Version 5, bars 1 to 6 (0 to 10.69 s): the opening, the drop and the title.
//
// 1. Bars 1-3. The film opens on the whole MacBook in the studio: a real camera push-in, rendered step
//    by step with a normal lens (public/studio/open8, plates.tsx), the opening's windows live on its
//    screen. It glides in from far and high from the first frame, passes the front view, travels into the
//    screen, and ends square to it, where the 3D stage takes over by a short registered cross-fade
//    (`openPlates`) while eight more windows open on the beats, each from the Dock's direction on a spring, opaque from its first frame (the old
//    cut's pile, src/launch/open.tsx, its windows and their accelerating rhythm). On bar 3 the
//    question comes in above the lid; on its third beat the pile starts to come apart in depth and
//    the camera swings round it (the old orbit, smaller: the keyboard is out of frame by then).
// 2. Bar 4, the stop-time bar, is the drop, cut to the music's own shape: on the stop hit (4:1)
//    everything holds; on the 808 and crash (4:2) the windows lift off the screen's plane, the camera
//    tilting with them; through the silence (4:3) they float; then they and the camera are pulled in, faster and
//    faster, and land as two stacks exactly on the push (4:4.5), the loudest sound so far, the two front windows last.
//    The laptop takes the blow: pushed in and let go, with one quick swing, the tab bars springing out of the windows.
// 3. Bars 5-6. As the laptop still swings from the blow, the page steps back under a thin veil, still a desk
//    one can see, and "This is [icon] Multisway" is set over it on the music's next accents, complete on 5:3. On 5:4 it springs
//    up and is the heading over the MacBook on 6:1, which comes out of the veil, seen straight from the front. On 6:2 the
//    title leaves straight up and the MacBook falls away, while "Stack windows from any app." is being drawn (grid.ts).
//    (No windows peek out of the stacks here and the camera does not swing round the MacBook: the title's flight leads straight to that line.)
//
// Every time is film T (1/30 s from the film's start) on the v5 bar grid (timeline.ts). Desk points
// are the scene's (1440 x SCENE_DESK.h under a 24 pt menu bar, worlds.ts; Stage3D maps them into the screen).

// ---------------------------------------------------------------- the desktop

const DW = 1440;
const DH = SCENE_DESK.h;
const ZL: Rect = { x: 0, y: 24, w: DW * 0.4, h: DH - 24 };
const ZR: Rect = { x: DW * 0.4, y: 24, w: DW * 0.6, h: DH - 24 };
const WL = stackFrame(ZL, true);
const WR = stackFrame(ZR, true);
/** The two stacks the pile lands in (the old cut's `LEFT`, `RIGHT`); front windows first. */
export const OPEN_LEFT: Kind[] = ["pdf", "browser", "code"];
export const OPEN_RIGHT: Kind[] = [
  "mail",
  "assistant",
  "notes",
  "sheet",
  "chat",
  "terminal",
  "gallery",
];

/**
 * Heights above the screen (desk points) of the two stacks, their bars, and what Stack draws over
 * them: the opening lands its stacks at exactly these, so its last frame and Stack's first agree.
 */
export const ZS = {
  left: 0.6,
  right: 1.8,
  barL: 2.4,
  barR: 3.0,
  zones: 3.6,
  carry: 4.2,
  ghost: 5.4,
};

/** The boundary between two output frames nearest `t` (60 fps): a switch there is one clean cut, never a blend of motion-blur samples. */
export const cutAt = (t: number) => (Math.round(t / FRAME - 0.5) + 0.5) * FRAME;

// ---------------------------------------------------------------- key times

const LAND = Math.round(bar(4, 4.5) / FRAME) * FRAME;
/** The opening's key times (film T). Exported for the sound pass; do not rename. */
export const OK = {
  /** The camera's push into the screen starts (under the glide, which runs from the first frame). */
  travel: 40,
  /** It has arrived, square to the screen. */
  arrive: bar(3, 2),
  /** The question comes in. */
  question: bar(3),
  /** The pile starts to come apart in depth, the camera swings round it. */
  explode: bar(3, 3),
  /** The stop hit: everything holds. */
  stop: bar(4),
  /** The 808 and crash: the windows lift off. */
  launch: bar(4, 2),
  /** Silence: they float. */
  silence: bar(4, 3),
  /** They are pulled in, the farthest first. */
  gather: LAND - 16.7,
  /** The drop, on the 808 push, on the output frame that is nearest to it: everything has landed, the tab bars on top. */
  land: LAND,
  /** The title is complete on the hit 5:3. */
  title: bar(5, 3) - 0.2,
  /** It springs up into the heading's place, over the MacBook, which comes back into focus. */
  up: bar(5, 4),
  /** End of the opening: Stack starts. */
  end: bar(7),
};

// ---------------------------------------------------------------- the pile

/**
 * The two front windows (the PDF and Mail) are opened with the shape of the stack frame they will
 * fill (WL, WR), their content laid out at that frame's size and drawn smaller, so their flight is a
 * uniform scale and a translation and they land as the very window the stack shows
 * (nothing re-wraps). The others keep their own shapes and tuck in under the front window.
 */
const FRONT_SCALE = { pdf: 0.9, mail: 0.75 };
/** The old pile (src/launch/open.tsx, `PILE`), its rhythm re-placed on the v5 beats: one window, then eight on an accelerating count from bar 1's third beat to the end of bar 3 (gaps of 2, 1.5, 1.5, 1.5, 1, 1 and 0.75 beats). */
export const PILE: { kind: Kind; rect: Rect; at: number }[] = [
  {
    kind: "pdf",
    rect: {
      x: 440,
      y: 108,
      w: Math.round(WL.w * FRONT_SCALE.pdf),
      h: Math.round(WL.h * FRONT_SCALE.pdf),
    },
    at: -100,
  },
  { kind: "terminal", rect: { x: -80, y: 140, w: 640, h: 420 }, at: bar(1, 3) },
  { kind: "browser", rect: { x: 650, y: 50, w: 860, h: 540 }, at: bar(2) },
  { kind: "chat", rect: { x: 1020, y: 390, w: 420, h: 560 }, at: bar(2, 2.5) },
  { kind: "sheet", rect: { x: 220, y: 480, w: 640, h: 480 }, at: bar(2, 4) },
  { kind: "gallery", rect: { x: -60, y: 510, w: 520, h: 430 }, at: bar(3, 1.5) },
  { kind: "notes", rect: { x: 700, y: 176, w: 480, h: 500 }, at: bar(3, 2.5) },
  { kind: "code", rect: { x: 290, y: 66, w: 560, h: 440 }, at: bar(3, 3.5) },
  {
    kind: "mail",
    rect: {
      x: 480,
      y: 236,
      w: Math.round(WR.w * FRONT_SCALE.mail),
      h: Math.round(WR.h * FRONT_SCALE.mail),
    },
    at: bar(3, 4.25),
  },
  // The assistant's window lies there from the start, under all the others: it was the first one open. It is last in this list so that every
  // other window keeps its place, its turn in the air and its time.
  { kind: "assistant", rect: { x: -70, y: 440, w: 520, h: 450 }, at: -101 },
];
/**
 * How far window i lies from its place in the list while the pile is flat (scene points): whole on the screen, 14 points clear of its edges. Four
 * of them hang over an edge in the list, as they float in the air; the screen would cut them there, in a straight line, and go on cutting them
 * after they have come off it, until the crash. So they spread to those places as the pile comes apart, and none is ever cut.
 */
const EDGE = 14;
const heldIn = (r: Rect) => ({
  x: clamp(r.x, EDGE, DW - EDGE - r.w) - r.x,
  y: clamp(r.y, 24 + EDGE, DH - EDGE - r.h) - r.y,
});
/** The windows of the count: the PDF and the eight that open on the beats. */
const N = PILE.length - 1;
const PILED = Array.from({ length: N }, (_, i) => i);
const FRONT_L = 0;
const FRONT_R = N - 1;
const homeOf = (k: Kind) =>
  OPEN_LEFT.includes(k)
    ? { rect: WL, front: FRONT_L }
    : { rect: WR, front: FRONT_R };

/** A window opening from the Dock: from 35 % of the way toward the bottom centre, at 80 % of its size, on a lively spring. */
const OPEN = {
  toward: 0.35,
  scale: 0.8,
  dock: { x: 720, y: SCENE_DESK.h },
  spring: { w: 16, z: 0.62 } as SpringCfg,
};
function opened(t: number, at: number, rect: Rect) {
  const p = spr(t, at, OPEN.spring);
  const k = OPEN.toward * (1 - p);
  const cx = rect.x + rect.w / 2;
  const cy = rect.y + rect.h / 2;
  return {
    rect: {
      ...rect,
      x: rect.x + (OPEN.dock.x - cx) * k,
      y: rect.y + (OPEN.dock.y - cy) * k,
    },
    scale: OPEN.scale + (1 - OPEN.scale) * p,
    shown: t >= cutAt(at),
  };
}

/** How far the pile has come apart in depth before the drop: 0 flat, 1 apart. It holds on the stop hit. */
const explodeAt = (t: number) =>
  ease.inOutCubic(clamp((t - OK.explode) / (OK.stop - OK.explode)));

/**
 * The order the windows leave for their stacks (indices into PILE): from the back of the pile to the
 * front, the PDF last. A window never has to come down through one that is still under it.
 */
const FLIGHT = [1, 2, 3, 4, 5, 6, 7, FRONT_R, FRONT_L];
/**
 * The landing. The windows hang in the silence; then they and the camera are pulled in together, faster and faster, and stop
 * dead on the push. The laptop takes the blow (`blown`): pushed in and let go, with one quick swing; the windows give a
 * little as they land, and the tab bars spring out of them.
 */
const PULL = { step: 0.95, power: 3.3 };
/** When each window starts its final flight, and when it lands: the fronts exactly on the push, the others a little before, under them. */
const startOf = (i: number) => OK.gather + FLIGHT.indexOf(i) * PULL.step; // (The assistant's, not in the list, one step before them all.)
const landOf = (i: number) =>
  i === FRONT_L || i === FRONT_R ? OK.land : OK.land - 1.5;
/** The final flight, 0..1: from rest, accelerating all the way into the landing, so the windows arrive at their fastest. */
const flight = (i: number, t: number) =>
  clamp((t - startOf(i)) / (landOf(i) - startOf(i))) ** PULL.power;
/** The blow, from the moment the front windows land: `push`, in within two frames and let go over a third of a second; `swing`, there and back (its first way out is 1). */
export const blowAt = (t: number) => {
  const u = (t - OK.land) / 30;
  if (u <= 0 || u > BLOW.for / 30) return { push: 0, swing: 0 };
  return { push: (1 - Math.exp(-u / 0.016)) * Math.exp(-u / 0.15), swing: (Math.exp(-13 * u) * Math.sin(35 * u)) / 0.605 };
};
/**
 * What the blow does to the camera's view of the laptop: in by about 4.5 % at its fullest, a little down, its top edge away from us.
 * Enough for the hit to be felt, too little to shake the picture. After `for` T there is nothing left of it.
 */
const BLOW = { zoom: 0.047, swing: { zoom: 0.0115, sy: 10.5, rx: 1.4 }, for: 30 };
/** The lift on the 808 and crash: up fast with a little overshoot, then held (weightless). */
const LIFT: SpringCfg = { w: 10, z: 0.62 };
/**
 * The PDF's way from the bottom of the pile to its front, in two steps, while the windows still lie parallel.
 * On the crash it comes up to just under Mail (`PASS`) and is drawn out from behind it, up and to the left,
 * while Mail makes room to the right (`DRAW`), as a sheet is drawn out of a pile. It comes over Mail (`OVER`) once it is
 * clear of it. In one step, under Mail, four fifths of it appeared between two frames.
 * It passes the code window between two output frames' shutters, so no frame blends the pictures before and after.
 */
const PASS: SpringCfg = { w: 60, z: 1 };
const UNDER = N - 1 - 0.5;
/** (It passes Mail at a little over a third of this, when there is a gap between the two from top to bottom, so nothing of it is seen.) */
const OVER = { from: OK.launch + 7.5, to: OK.launch + 19.5 };
/** How far it is drawn out, and Mail the other way (scene points: together far enough that nothing of Mail is under the PDF as that comes over it), and the share of that each keeps once the PDF has come to rest in front. */
const DRAW = {
  from: OK.launch + 2.5,
  spring: { w: 22, z: 1 } as SpringCfg,
  pdf: { x: -230, y: -90, keep: { x: 0.6, y: 0.2 } },
  mail: { x: 262, y: 45, keep: { x: 0.458, y: 0.2 } },
};
const drawn = (i: number, t: number) => {
  const by = i === FRONT_L ? DRAW.pdf : i === FRONT_R ? DRAW.mail : null;
  if (!by) return { x: 0, y: 0 };
  const out = spr(t, DRAW.from, DRAW.spring);
  const rest = tween(t, OVER.from + 1, OVER.to + 16);
  return { x: by.x * out * lerp(1, by.keep.x, rest), y: by.y * out * lerp(1, by.keep.y, rest) };
};
/** The PDF's place in the pile's order from then on: over a layer clear of Mail, the last to come in. */
const IN_FRONT = N + 0.6;
/** The windows start to turn in the air only once the PDF is through (0 parallel, 1 turning freely). */
const turning = (t: number) => tween(t, OK.launch + 9, OK.launch + 20);
/** The settle on landing: a damped wobble, 0 at the landing, out and back (the way back is a seventh of the way out). */
const settle = (t: number, at: number, w = 1.15, z = 0.52) => {
  const u = t - at;
  if (u <= 0) return 0;
  return Math.exp(-z * w * u) * Math.sin(w * u * Math.sqrt(1 - z * z));
};

/** The most a window leans in the air (degrees). */
const TILT = { x: 4, y: 4.5 };
/** How much the windows behind the PDF step back while it floats (a share of their brightness), so the eye stays on it and not on Mail's blue line. */
const DIM = 0.12;

/** A seeded number in -1..1 for window i. */
const seed = (i: number, k: number) =>
  Math.sin(i * 12.9898 + k * 78.233) * 0.5 +
  Math.sin(i * 4.1414 + k * 9.17) * 0.5;

/** Window i's place in its stack: the front windows the stack's frame itself; the others the largest rect of their own shape inside it, top-left, under the front window. */
function stackRect(i: number): Rect {
  const w = PILE[i];
  const target = homeOf(w.kind).rect;
  const s = Math.min(target.w / w.rect.w, target.h / w.rect.h);
  return { x: target.x, y: target.y, w: w.rect.w * s, h: w.rect.h * s };
}
const layoutOf = (i: number) =>
  i === FRONT_L
    ? { w: WL.w, h: WL.h }
    : i === FRONT_R
      ? { w: WR.w, h: WR.h }
      : { w: PILE[i].rect.w, h: PILE[i].rect.h };

/** The stacking order: the order the windows came in; on the launch the buried PDF (the answer to the question) passes to the very front, and stays there until it lands. */
const orderOf = (i: number, t: number) =>
  i === FRONT_L
    ? lerp(
        lerp(0, UNDER, spr(t, OK.launch, PASS)),
        IN_FRONT,
        tween(t, OVER.from, OVER.to),
      )
    : i === N
      ? -0.5
      : i;

/** Window i's pose: rect (scene points), height above the screen, its turn in the air, scale, and whether it is still shown. */
function pose(i: number, t: number) {
  const w = PILE[i];
  const e = explodeAt(t);
  const lift = spr(t, OK.launch, LIFT);
  // (The Assistant's window, the lowest, stays on the screen until the crash.)
  const held = heldIn(w.rect), hold = 1 - (i === N ? clamp(lift) : e);
  const base = { ...w.rect, x: w.rect.x + held.x * hold, y: w.rect.y + held.y * hold };
  const o = opened(t, w.at, base);
  const order = orderOf(i, t);
  const k = flight(i, t);
  // In the air: the pile apart (the old cut's 84 pt a layer, smaller), then lifted on the crash,
  // drifting up slowly through the silence. The windows turn in one shared 3D space, so the gaps
  // between them must stay wider than their turns reach: the random part of the height is small.
  // (Flat, a hair apart only: the rendered push-in shows the pile with no depth at all, and at 0.6 pt
  // a layer the two pictures were 0.3 px apart at the hand-over.)
  const floatUp = Math.max(0, t - OK.launch) * (0.9 + 0.1 * seed(i, 1));
  const zAir =
    order * (0.2 + 66.4 * e) +
    lift * (70 + 20 * order + 8 * seed(i, 2)) +
    floatUp;
  // Landed: a hair apart, in the order they came down, so none passes another on the way. The PDF
  // comes down last, just over Mail, and sinks to its own height once they lie side by side.
  const zStack =
    i === FRONT_L
      ? lerp(ZS.right + 0.05, ZS.left, tween(t, OK.land, OK.land + 4))
      : i === FRONT_R
        ? ZS.right
        : 0.5 + 0.15 * (i === N ? -0.5 : i);
  const z = lerp(zAir, zStack, k);
  // Its turn in the air, gone by the landing.
  const air = lift * (1 - k);
  const tilt = air * turning(t);
  const turn = {
    z:
      air * 3.2 * seed(i, 3) + air * Math.sin((t - OK.launch) * 0.05 + i) * 0.8,
    x: tilt * TILT.x * seed(i, 4),
    y: tilt * TILT.y * seed(i, 5),
  };
  // Where it is: the pile rect until the flight, then a uniform scale and a translation to its place in the stack.
  const pulled = drawn(i, t);
  const from = t < OK.launch ? o.rect : { ...base, x: base.x + pulled.x, y: base.y + pulled.y };
  const to = stackRect(i);
  const drift = air * 16;
  const rect = {
    x: lerp(from.x + seed(i, 6) * drift, to.x, k),
    // The PDF floats a little higher, so the whole of it is in the frame.
    y: lerp(
      from.y +
        seed(i, 7) * drift -
        air * 8 -
        (i === FRONT_L ? 26 * tilt : 0),
      to.y,
      k,
    ),
    w: lerp(from.w, to.w, k),
    h: lerp(from.h, to.h, k),
  };
  // The settle: a squash and a little give in height as it lands.
  const wob = settle(t, landOf(i));
  return {
    rect,
    z: z + Math.max(0, -wob) * 2,
    turn,
    scale: (t < OK.launch ? o.scale : 1) * (1 - 0.03 * wob),
    shown: o.shown,
    k,
  };
}

/** The tab bars spring out of the front windows' top edges as they hit. */
const barIn = (t: number) =>
  clamp(spr(t, OK.land - 0.6, { w: 23, z: 0.5 }), 0, 1.16);
/** The front windows' top corners square as their bars arrive. */
const squareAt = (t: number) => clamp(spr(t, OK.land - 1, S.snap));

// ---------------------------------------------------------------- camera

/** In the screen: the whole lid, the caption line clear above it. The rendered push ends on this framing. */
const SCREEN_IN: Partial<View> = {
  x: 720,
  y: 460,
  zoom: 0.9,
  sx: 960,
  sy: 616,
};
/** Round the pile as it comes apart (the old orbit, held within the stage's limits). */
const ORBIT: Partial<View> = {
  x: 730,
  y: 470,
  zoom: 0.87,
  z: 130,
  rx: 10,
  ry: -20,
  sx: 960,
  sy: 668,
};
/** The camera lifts and turns with the windows through the silence. */
const AIR: Partial<View> = {
  x: 735,
  y: 470,
  zoom: 0.88,
  z: 250,
  rx: 14,
  ry: -26,
  sx: 960,
  sy: 690,
};
/** Into the landing at the windows' own pace, over the last `PULL_IN` T: slowly off, at its fastest as it stops. It only ever comes nearer. */
const PULLED = (x: number) => clamp(x) ** 2.9;
const PULL_IN = 13.4;
/** The tidy desk under the title. */
const LANDED: Partial<View> = {
  x: 720,
  y: 455,
  zoom: 0.9,
  z: 0,
  rx: 0,
  ry: 0,
  sx: 960,
  sy: 616,
};
/**
 * As the title goes up over it the MacBook is seen straight, from the front, and comes a hair nearer, evenly, so that the picture is alive; it
 * falls away out of that. (No swing from side to side after the title.)
 */
const NEARER: Partial<View> = { ...LANDED, zoom: 0.915, sy: 623.5 }; // (The lid's top stays where it is, under the title.)
/** The camera's keys through the blow: `LANDED` as the hit moves it, close enough together that they are one curve. */
const BLOWN: ViewKey[] = Array.from({ length: BLOW.for * 4 }, (_, i): ViewKey => {
  const t = OK.land + (i + 1) / 4;
  const { push, swing } = blowAt(t);
  return [
    t,
    {
      zoom: LANDED.zoom! * (1 + BLOW.zoom * push + BLOW.swing.zoom * swing),
      sy: LANDED.sy! + BLOW.swing.sy * swing,
      rx: BLOW.swing.rx * swing,
    },
    (x) => x,
  ];
});
/** The slight turn the stage waits in, and starts its swing round the pile from. The lid sinks in the frame with the swing, whose raised corner would otherwise come up to the question. */
const TURN: Partial<View> = { rx: 1.5, ry: -1, sy: SCREEN_IN.sy };
/** The push's end; `sy` is on the swing's own keys by then. */
const { sy: _sy, ...ARRIVED } = SCREEN_IN;

/**
 * The opening's camera keys for the 3D stage (film T). Each property rests at every key that sets it
 * (camera.ts, `viewPath`), so a key may set only some of them. Until the hand-over (`HAND`) the picture
 * is the rendered push-in and the stage only waits, framed as the push ends; the swing's start (bar 3)
 * is carried by the push's placement until then.
 */
export const OPEN_VIEW: ViewKey[] = [
  [0, { ...SCREEN_IN, ...TURN }],
  [bar(3), TURN],
  [OK.arrive, ARRIVED],
  [OK.explode, { z: 0 }],
  [OK.stop, ORBIT],
  [OK.launch, ORBIT],
  [OK.land - PULL_IN, AIR],
  [OK.land, LANDED, PULLED],
  ...BLOWN,
  [OK.up, LANDED],
  // (The MacBook is falling by now, from 6:2 on: grid.ts, `dipAt`.)
  [bar(6, 2) + 8, NEARER, ease.smoother],
  [OK.end + 4, FULL],
];

/** The window of the count that opened last, by its place in the pile. */
const newest = (t: number) => PILE.filter((w, i) => i < N && t >= cutAt(w.at)).length - 1;
/** The app named in the menu bar: the newest window's, then Mail (the right stack's front window keeps the focus). */
export const openApp = (t: number) =>
  APPS[PILE[newest(t)].kind].app;

// ---------------------------------------------------------------- the rendered push-in

const MOVE = moveOf("studio/open8", openMove);
/**
 * The hand-over to the stage: the push fades out over it in 8 T, once it has as good as arrived and
 * before the stage's swing has turned far enough to show the photograph's edge.
 */
export const HAND = { from: 116, to: 124 };
/** The push is laid onto the stage's screen (its own drift and turn) over these T: exactly there from the hand-over's start. */
const ONTO = 92;
/**
 * The step of the path that shows the whole laptop from the front, and when it is passed (T). The
 * path starts farther out and higher (171 steps, the front at 70); a shorter path of 121 steps starts
 * at the front itself.
 */
const FRONT = { step: MOVE.last > 120 ? 70 : 0, at: 52 };
/** The share of the way in from the front that the drift takes; the push takes the rest. */
const DRIFT = 0.44;

const driftAt = (t: number) =>
  DRIFT *
  (MOVE.last - FRONT.step) *
  (1 - (1 - clamp(t / OK.arrive)) ** 2);
/** What the glide in has to cover besides the drift to be at the front view on time. */
const GLIDE = Math.max(0, FRONT.step - driftAt(FRONT.at));

/** The glide in, 0 to 1: already moving at the first frame, but unhurried, so the high, far view is seen before the camera swoops down. */
const glided = (t: number) => {
  const u = clamp(t / FRONT.at);
  return 0.45 * (u - 2 * u ** 2 + u ** 3) + 3 * u ** 2 - 2 * u ** 3;
};

/**
 * The push's step at time t, one continuous move (C1) that never stops: a drift that slows evenly from
 * the first frame to the arrival; over it the glide in, spent as the front view is passed, so the laptop
 * is read at the drift's pace (1.3 to 1.8 s); and under both the CAMERA_EASE push into the screen.
 */
const stepAt = (t: number) =>
  driftAt(t) +
  GLIDE * glided(t) +
  (MOVE.last - GLIDE - driftAt(OK.arrive)) *
    CAMERA_EASE(clamp((t - OK.travel) / (OK.arrive - OK.travel)));

/** The push at time t: its step and where its grid lies in the frame, given the stage's camera then. */
const pushAt = (t: number, view: View) => {
  const f = stepAt(t);
  return { f, placement: onStage(MOVE, f, view, tween(t, ONTO, HAND.from)) };
};

/** How fast the rendered push-in moves the picture at time t, px per T (for the sound list, cues.ts). */
export const pushSpeed = (t: number, view: View) => (t < HAND.to ? moveSpeed(MOVE, (k) => pushAt(k, view), t) : 0);

/** The stage is drawn from the hand-over on. */
export const openStage = (t: number) => t >= HAND.from;

/** The rendered push-in with the opening's windows on its screen (frame space, under the lines), gone once the stage has taken over. */
export const openPlates = (t: number, view: View) => {
  if (t >= HAND.to) return null;
  const { f, placement } = pushAt(t, view);
  return (
    <PlateMove
      move={MOVE}
      f={f}
      speed={stepAt(t + FRAME / 2) - stepAt(t - FRAME / 2)}
      placement={placement}
      opacity={1 - tween(t, HAND.from, HAND.to)}
      screens={{
        macbook: {
          desk: MACBOOK_DESK,
          soften: screenWidth(f) < SOFT.until ? SOFT.blur : undefined,
          node: (
            <MacbookInterface app={openApp(t)} world={WORLDS.A}>
              {openOver(t)}
            </MacbookInterface>
          ),
        },
      }}
    />
  );
};

/** The screen's low-pass while it is shown much smaller than its size (plates.tsx, `PlateScreen`), let go once it is `until` px wide in the frame, in the fastest part of the push. */
const SOFT = { blur: 0.85, until: 1130 };
const screenWidth = (f: number) => {
  const [a, b] = filmQuad(MOVE, "macbook", f);
  return Math.hypot(b[0] - a[0], b[1] - a[1]);
};

/** Windows spring open and fly faster than the camera moves: at least this speed (px per T, nine samples) from the first one that opens; in the pull and the blow, all the samples there are. */
const WINDOWS = 120;
const HIT = { from: OK.land - 12, to: OK.land + 8, speed: 420 };
/** The opening's fastest motion (chapters.ts, `motion`). */
export const openMotion = (t: number, view: View) =>
  Math.max(
    t >= PILE[1].at - 1 ? WINDOWS : 0,
    t > HIT.from && t < HIT.to ? HIT.speed : 0,
    t < HAND.to ? moveSpeed(MOVE, (k) => pushAt(k, view), t) : 0,
  );

// ---------------------------------------------------------------- drawing

/**
 * The screen's rectangle in scene points under the menu bar: a layer in depth is clipped to it (the old cut clipped each layer to its
 * display), less and less as it lifts off (`free` 0 to 1). It is a box that cuts what runs over it: with a `clip-path` here the browser
 * now and then drew a frame without the windows (about one still in thirty).
 */
const CLIP = { top: 24, radius: 12 };
const Clip: React.FC<{ free: number; children: React.ReactNode }> = ({
  free,
  children,
}) => {
  const f = free * 260;
  return (
    <div
      style={{
        position: "absolute",
        left: -f,
        top: CLIP.top - f,
        width: DW + 2 * f,
        height: DH - CLIP.top + 2 * f,
        overflow: free >= 1 ? undefined : "hidden",
        borderRadius: `0 0 ${CLIP.radius}px ${CLIP.radius}px`,
      }}
    >
      <div style={{ position: "absolute", left: f, top: f - CLIP.top, width: DW, height: DH }}>{children}</div>
    </div>
  );
};

/** A window's turn in the air. It is flat while the pile lies in the screen; on a flat interface (Stage3D.tsx, `FlatLayers`) there is none. */
const Turned: React.FC<{
  rect: Rect;
  turn: { x: number; y: number; z: number };
  children: React.ReactNode;
}> = ({ rect, turn, children }) => {
  const flat = React.useContext(FlatLayers);
  return (
    <div
      style={{
        position: "absolute",
        left: 0,
        top: 0,
        ...(!flat && {
          transformStyle: "preserve-3d",
          transformOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px`,
          transform: `rotateX(${turn.x}deg) rotateY(${turn.y}deg) rotate(${turn.z}deg)`,
        }),
      }}
    >
      {children}
    </div>
  );
};

/**
 * The shadows of the two front windows on the screen under them: wide, faint and a little lower while they are high up,
 * closing in and darkening as they come down, tight round them at the touch; then they let go. This is what tells the
 * landing. (Drawn outside the windows' own shape only, over the ones that are down already.)
 */
const CAST = { peak: 0.7, come: 4, go: 14 };
const Shadows: React.FC<{ t: number }> = ({ t }) => {
  const off = 1 - tween(t, OK.land, OK.land + CAST.go, ease.inOutCubic);
  if (t < OK.launch || off <= 0.001) return null;
  const cast = [FRONT_L, FRONT_R].map((i) => {
    const p = pose(i, t);
    const h = Math.max(0, p.z - 2);
    const dark = CAST.peak * Math.exp(-h / 200) * clamp(p.k * 8);
    if (dark < 0.004) return null;
    const bar = STRIP * clamp(barIn(t));
    return (
      <div
        key={i}
        style={{
          position: "absolute",
          left: 0,
          top: 0,
          width: p.rect.w,
          height: p.rect.h + bar,
          transform: `translate(${p.rect.x}px, ${p.rect.y - bar}px)`,
          borderRadius: `16px 16px ${WINDOW_CORNER}px ${WINDOW_CORNER}px`,
          boxShadow: `0 ${(5 + 0.09 * h).toFixed(2)}px ${(20 + 0.3 * h).toFixed(2)}px ${(2 + 0.02 * h).toFixed(2)}px rgba(8,12,24,${dark.toFixed(4)})`,
        }}
      />
    );
  });
  // In parts, each a box that cuts what runs over it (see `Clip`): the lit screen (its menu bar too: 46 pt on the screen, 24 of them
  // in the scene), above the stacks and at the right; and the left window's place. There the right window's shadow is seen only from
  // the touch on, when the left window has come down beside it: so there it comes up over the first few frames, and goes with the rest.
  const part = (key: string, x: number, y: number, w: number, show: number, round = 0) => (
    <div key={key} style={{ position: "absolute", left: x, top: y, width: w, height: (y < 0 ? L.t : DH) - y, overflow: "hidden", borderRadius: `0 0 0 ${round}px`, opacity: show }}>
      <div style={{ position: "absolute", left: -x, top: -y, width: DW, height: DH }}>{cast}</div>
    </div>
  );
  const L = { r: WL.x + WL.w, t: WL.y - STRIP };
  return (
    <>
      {part("top", 0, -22, DW, off)}
      {part("right", L.r, L.t, DW - L.r, off)}
      {part("left", 0, L.t, L.r, t < OK.land ? 1 : off * tween(t, OK.land + 1.5, OK.land + 1.5 + CAST.come), 12)}
    </>
  );
};

/**
 * A tab bar, `grown` out of its front window's top edge (0 to 1, and a little past it as it springs); `give`: how far that edge has come
 * down as the window settles. (The box round it is not faded and keeps its depth: the glass has to see the desktop behind it.)
 */
const Bar: React.FC<{ zone: Rect; tabs: Kind[]; grown: number; give: number }> = ({
  zone,
  tabs,
  grown,
  give,
}) => (
  <div
    style={{
      ...DEEP,
      position: "absolute",
      left: 0,
      top: 0,
      width: 0,
      height: 0,
      translate: `0 ${give}px`,
      scale: `1 ${grown}`,
      transformOrigin: `0px ${zone.y + STRIP}px`,
    }}
  >
    <TabBar zone={zone} tabs={tabs} selected={0} z={12} opacity={clamp(grown * 2.5)} />
  </div>
);

/**
 * What the opening draws above the screen's plane (Stage3D's `over` pass): the pile, its flight, the
 * two stacks, their shadows and tab bars. Everything of the opening is here, so nothing has
 * to change pass while it moves. A plain function returning keyed layers, so a scene that follows
 * keeps the same elements (studio/kit.tsx, `Slot`).
 */
export function openOver(t: number): React.ReactElement[] {
  const out: React.ReactElement[] = [];
  const top = newest(t);
  const lift = spr(t, OK.launch, LIFT);
  const landed = t >= OK.land;
  if (!landed) {
    // (The lowest first: on the flat interface of the rendered push-in the order of drawing is the order of the pile.)
    [N, ...PILED].forEach((i) => {
      const w = PILE[i];
      if (t < w.at - 1) return;
      const p = pose(i, t);
      if (!p.shown) return;
      const isFront = i === FRONT_L || i === FRONT_R;
      const e = explodeAt(t);
      // The focus: the middle of the pile, then the PDF, once it has come to the front.
      const focus = lerp(N - 2.6, orderOf(FRONT_L, t), clamp(spr(t, OK.launch, PASS)));
      const far = Math.abs(orderOf(i, t) - focus);
      const blur = far * 0.35 * Math.max(e, lift) * (1 - p.k);
      const dim = i === FRONT_L ? 0 : DIM * clamp(lift) * (1 - p.k);
      const filter = [
        blur > 0.05 && `blur(${blur.toFixed(2)}px)`,
        dim > 0.001 && `brightness(${(1 - dim).toFixed(4)})`,
      ]
        .filter(Boolean)
        .join(" ");
      const left = i === FRONT_L;
      out.push(
        <Layer
          key={isFront ? (left ? "front-L" : "front-R") : `pile-${w.kind}`}
          z={p.z}
        >
          {/* The window's turn in the air is outside the clip (a clip flattens what it holds), so it
              turns in depth; the clip turns with it, which is harmless: it has let the window go by
              then (the turn is zero while the pile lies in the screen). */}
          <Turned rect={p.rect} turn={p.turn}>
            {/* (Flat on the screen its edge cuts the windows' shadows; it lets go as soon as they come off it.) */}
            <Clip free={Math.max(lift, i === N ? 0 : clamp(e * 6), 0) * (1 - p.k)}>
              <div
                style={{
                  position: "absolute",
                  left: 0,
                  top: 0,
                  filter: filter || undefined,
                }}
              >
                <Win
                  kind={w.kind}
                  rect={p.rect}
                  z={10}
                  focused={i === top}
                  scale={p.scale}
                  square={isFront ? squareAt(t) : clamp((p.k - 0.9) * 10)}
                  layout={layoutOf(i)}
                  fit="scale"
                  shadow={isFront ? 1 : 1 - clamp((p.k - 0.8) * 5)}
                />
              </div>
            </Clip>
          </Turned>
        </Layer>,
      );
    });
  } else {
    // The tidy desk: each stack's front window as it settles from its landing (the others are under it), as the Stack chapter takes them over.
    // The right window casts none of its own (it would fall across the left window; Stack and Switch draw none either): `Shadows` has it.
    const left = pose(FRONT_L, t);
    const right = pose(FRONT_R, t);
    // They give as one sheet: the edge between them stays where it is (each about its own middle, the dark desktop flashed up between them).
    const give = { l: ((1 - left.scale) * WL.w) / 2, r: ((1 - right.scale) * WR.w) / 2 };
    out.push(
      <Layer key="front-L" z={left.z}>
        <Clip free={0}>
          <Win
            kind="pdf"
            rect={{ ...WL, x: WL.x + give.l }}
            z={10}
            scale={left.scale}
            square={squareAt(t)}
            anchor="bottom"
          />
        </Clip>
      </Layer>,
      <Layer key="front-R" z={right.z}>
        <Clip free={0}>
          <Win
            kind="mail"
            rect={{ ...WR, x: WR.x - give.r }}
            z={10}
            scale={right.scale}
            square={squareAt(t)}
            anchor="bottom"
            focused
            shadow={0}
          />
        </Clip>
      </Layer>,
    );
  }
  const grown = barIn(t);
  const give = (i: number, h: number) => (landed ? ((1 - pose(i, t).scale) * h) / 2 : 0);
  if (grown > 0.001)
    out.push(
      <Layer key="bar-L" z={ZS.barL}>
        <Bar zone={ZL} tabs={OPEN_LEFT} grown={grown} give={give(FRONT_L, WL.h)} />
      </Layer>,
      <Layer key="bar-R" z={ZS.barR}>
        <Bar zone={ZR} tabs={OPEN_RIGHT} grown={grown} give={give(FRONT_R, WR.h)} />
      </Layer>,
    );
  if (t >= OK.launch && t < OK.land + CAST.go)
    out.push(
      <Layer key="cast" z={1.74}>
        <Shadows t={t} />
      </Layer>,
    );
  return out;
}

/** The opening's over pass as a component (light shadows: the macOS shadow of these windows is drawn by `Win`). */
export const OpenOver: React.FC<{ t: number }> = ({ t }) => {
  const look = useLook();
  return <RealLook.Provider value={look}>{openOver(t)}</RealLook.Provider>;
};

/** Nothing of the opening lies in the screen's plane (the desktop and menu bar are Stage3D's). */
export const openUnder = (_t: number) => null;

// ---------------------------------------------------------------- the two lines (frame space)

const QUESTION = "Where did that window go?";
/** The question: in on bar 3, word by word; out on the crash. */
export const QUESTION_AT = { in: OK.question, out: OK.launch };
/**
 * The title's times. It is set on three accents, an eighth apart: "This is" on 5:2, the icon on 5:2.5, the name on the hit 5:3. (The song
 * plays the first two a little before the counted beat, by 0.9 and 0.8 T; so does the title.)
 */
export const TITLE_AT = {
  /** The page under it steps back. It starts gently, just after the landing, and is as good as calm when the first letter shows. */
  soft: OK.land + 0.4,
  softFor: 14.5,
  words: bar(5, 2) - 0.9,
  icon: bar(5, 2.5) - 0.8,
  /** Complete: the name is out, the icon's last pane is in its place. */
  set: OK.title,
  /** It springs up into the heading's place, on a beat, and is there on the next (`FLIGHT_UP`); the page under it clears as it goes. */
  up: OK.up,
  /** It leaves like a caption, straight up and out of the frame, as the MacBook falls. */
  out: STACK_T.start,
};
/** The title's flight: it is first in the heading's place 14.2 T after it sets out, and hardly swings past. */
export const FLIGHT_UP: SpringCfg = { w: 10, z: 0.84 };

const type: React.CSSProperties = {
  fontFamily: FONT,
  fontVariationSettings: '"opsz" 32',
  letterSpacing: "-0.035em",
  lineHeight: 1.1,
  color: INK,
  whiteSpace: "pre",
};

/** A word that rises into place on the old cut's spring. */
const rise = (t: number, at: number, travel = 0.36) => {
  const p = spr(t, at, S.ui);
  const b = (1 - tween(t, at, at + 10, ease.outCubic)) * 6;
  return {
    display: "inline-block",
    opacity: clamp(p * 1.7),
    translate: `0 ${(1 - clamp(p, 0, 1.05)) * travel}em`,
    filter: b > 0.05 ? `blur(${b.toFixed(2)}px)` : undefined,
  } as const;
};

/** The title's size, and its line's centre; as the heading it is a little larger than a caption, on the caption's line. */
const TITLE = { size: 150, y: 500, heading: (CAPTION.size + 4) / 150 };
/**
 * The title's icon, the app's own as it stands in the Dock: its dark ground sets it off from the light studio, which the
 * mark alone does not do. Its side, in em of the line.
 */
const ICON = 1.105;
/** The name comes out from behind the icon: off at once, and into its place without a stop on the way. */
const OUT_OF = bezier(0.3, 0, 0.25, 1);

/**
 * The title as it is said: "This" and "is" come up from behind the line's lower edge, one after the other; the icon lands
 * on the next accent; and "Multisway" opens from behind it, left to right, coming into focus, while the icon's last pane
 * goes into its place. All of it is complete, and still, on `TITLE_AT.set`.
 */
const Title: React.FC<{ t: number; size: number }> = ({ t, size }) => {
  const A = TITLE_AT;
  // (An ease that settles is within a hundredth of its place after four fifths of its time: that is what lands on the accent.)
  const word = (delay: number): React.CSSProperties => {
    const p = tween(t, A.words - 7.6 + delay, A.words + 0.4 + delay, ease.outCubic);
    return { display: "inline-block", transform: `translateY(${(1 - p) * 95}%)`, filter: p < 1 ? `blur(${((1 - p) * 5).toFixed(2)}px)` : undefined };
  };
  const land = tween(t, A.icon - 7, A.icon + 1.5, ease.outCubic);
  const open = tween(t, A.icon - 3.5, A.set + 0.8, OUT_OF);
  return (
    <>
      <span style={{ display: "flex", gap: "0.22em", fontWeight: 470, clipPath: "inset(-0.3em -0.3em 0 -0.3em)" }}>
        <span style={word(0)}>This</span>
        <span style={word(1.65)}>is</span>
      </span>
      <span style={{ display: "inline-flex", alignItems: "center", gap: "0.21em" }}>
        <span
          style={{
            position: "relative",
            zIndex: 1,
            display: "block",
            width: `${ICON}em`,
            height: `${ICON}em`,
            filter: "drop-shadow(0 5px 7px rgba(11,19,34,0.24))",
            opacity: clamp(land * 2),
            transform: `translateY(${(1 - land) * 26}%) scale(${0.8 + 0.2 * land})`,
          }}
        >
          <DockIcon
            size={size * ICON}
            id="v5-title"
            fixed={tween(t, A.icon - 7, A.icon, ease.outCubic)}
            frontDraw={tween(t, A.icon - 5, A.set, ease.outCubic)}
            front={tween(t, A.icon - 3, A.set - 3, ease.inOutCubic)}
            swing={tween(t, A.set - 7.5, A.set + 0.5, ease.outCubic)}
          />
        </span>
        <span
          style={{
            display: "inline-block",
            // (Room for the y under the mask, below and to the right: the tight spacing ends the box inside the letter.)
            padding: "0 0.08em 0.15em 0",
            margin: "0 -0.08em -0.15em 0",
            maskImage: open < 1 ? `linear-gradient(to right, #000 ${open * 132 - 32}%, transparent ${open * 132}%)` : undefined,
            transform: open < 1 ? `translateX(${(open - 1) * 0.34}em)` : undefined,
            filter: open < 1 ? `blur(${((1 - open) * 7).toFixed(2)}px)` : undefined,
          }}
        >
          Multisway
        </span>
      </span>
    </>
  );
};

/**
 * The page under the title, over the whole picture: `blur` px out of focus, `colour` of its colour left, and `veil` of the
 * backdrop's grey over it. It is still a desk with its windows, a step behind the letters, and is sharp again as they go up.
 */
const PAGE = { blur: 5.5, colour: 0.75, veil: 0.66 };

/**
 * The question above the lid, then the answer: the page steps back, "This is [icon] Multisway" is set large over it; it springs up
 * into the heading's place as the page comes back into focus under it; and it leaves straight up. Dark type, no glow.
 */
export const OpeningLines: React.FC<{ t: number }> = ({ t }) => {
  if (t < OK.question - 1 || t > OK.end) return null;
  const qOut = tween(t, QUESTION_AT.out, QUESTION_AT.out + 10, ease.inOutCubic);
  const A = TITLE_AT;
  const soft =
    tween(t, A.soft, A.soft + A.softFor) *
    (1 - tween(t, A.up, A.up + 10));
  // (The blur comes a little after the grey: the first px of it takes the text away, and would be a step.)
  const page = `blur(${(PAGE.blur * soft ** 1.6).toFixed(2)}px) saturate(${lerp(1, PAGE.colour, soft).toFixed(3)})`;
  const up = spr(t, A.up, FLIGHT_UP);
  return (
    <AbsoluteFill>
      {qOut < 1 && t < QUESTION_AT.out + 12 && (
        <div
          style={{
            position: "absolute",
            left: 0,
            right: 0,
            top: CAPTION.y - qOut * 24,
            translate: "0 -50%",
            textAlign: "center",
            opacity: 1 - qOut,
            filter:
              qOut > 0.02 ? `blur(${(qOut * 7).toFixed(2)}px)` : undefined,
            ...type,
            fontSize: CAPTION.size,
            fontWeight: 600,
          }}
        >
          {QUESTION.split(" ").map((w, i, all) => (
            <span key={i} style={rise(t, QUESTION_AT.in + i * 2.6)}>
              {w}
              {i < all.length - 1 ? " " : ""}
            </span>
          ))}
        </div>
      )}
      {soft > 0.001 && (
        <AbsoluteFill
          style={{
            background: `rgba(232,230,231,${(PAGE.veil * soft).toFixed(4)})`,
            backdropFilter: page,
            WebkitBackdropFilter: page,
          }}
        />
      )}
      {t >= A.words - 8 && t < A.out + LEAVE.for && (
        <div
          style={{
            position: "absolute",
            left: 0,
            right: 0,
            top: 0,
            translate: `0 calc(-50% + ${(lerp(TITLE.y, CAPTION.y, up) - leaving(t, A.out)).toFixed(3)}px)`,
            scale: String(lerp(1, TITLE.heading, clamp(up, 0, 1.02))),
            // (A tilt of a few thousandths of a degree: level text moves in whole pixels.)
            rotate: t > A.up ? "0.004deg" : undefined,
            display: "flex",
            justifyContent: "center",
            alignItems: "center",
            gap: TITLE.size * 0.25,
            ...type,
            fontSize: TITLE.size,
            fontWeight: 680,
          }}
        >
          <Title t={t} size={TITLE.size} />
        </div>
      )}
    </AbsoluteFill>
  );
};

/** The film fades in from black over its first 6 T. */
export const openFade = (t: number) => 1 - tween(t, 0, 5, ease.outCubic);

/** For the sound pass and the checks (read-only): window i's progress on its flight to its stack, 0..1, and its pose. */
export { flight as pileFlight, pose as pilePose };
