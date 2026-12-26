import { Glass } from "./glass";
import React from "react";
import { FONT } from "../theme";
import { clamp, ease, glide2, S, spr, tween } from "../lib/motion";
import { bezier } from "./camera";
import { LEAVE, leaving } from "./grid";
import { Pointer } from "../stage/Overlays";
import { Layer } from "./Stage3D";

// Shared pieces of v5 in frame space and on the screen: the chapter caption, the hint chip and the
// pointer. Their motion is the landing-page cut's (src/launch/kit.tsx: `Header`, `Hints`, `Ptr`);
// their look is the light studio's (near-black type, one accent blue, white chips, neutral shadows).

/** Caption text: near black on the light studio. */
export const INK = "#1C1C1E";
/** The one accent, darkened to read on the light backdrop (src/studio/kit.tsx, `ACCENT_INK`). */
export const ACCENT_INK = "#2856B5";

export type ChapterItem = {
  at: number;
  out: number;
  word: string;
  rest: string;
  /** Shown from here only, already at rest: a grid headline (titles.tsx) has just set the same words on the same line. */
  from?: number;
  /** It leaves straight up and out of the frame, without a fade, as the MacBook moves down (grid.ts, `leaving`). */
  lift?: boolean;
};

/**
 * Caption: its line's centre (frame px) and size. Bigger than the studio cut's 64 px; 84
 * px is the largest that keeps the descender of "place" clear of the lid's top edge in the close
 * TABS framing (88 px touched it).
 */
export const CAPTION = { y: 74, size: 84 };
/**
 * The caption's two moves, the old header's (src/launch/kit.tsx, `HEAD`), its travel scaled with the
 * type. In: it fades over `fadeIn` T while its blur clears over `blurIn` T and it rises `rise` px on
 * a critically damped spring. Out: it lifts and fades over `outFor` T.
 */
// The blur is gone while the line still moves about a pixel a frame: a blurred line is drawn on whole pixels too (see `Header`).
const HEAD = { fadeIn: 9, blurIn: 7, outFor: 11, rise: 30, blur: 7 };
const RISE = { w: 13, z: 1 };

/** The chapter's sentence, centred above the screen, first word in the accent. Never tilts or scales with the camera. */
export const Header: React.FC<{ t: number; items: ChapterItem[] }> = ({ t, items }) => (
  <>
    {items
      .filter((c) => t >= (c.from ?? c.at) && t < c.out + (c.lift ? LEAVE.for : HEAD.outFor))
      .map((c) => {
        const rise = 1 - spr(t, c.at, RISE);
        const show = tween(t, c.at, c.at + HEAD.fadeIn, ease.outCubic);
        const out = c.lift ? 0 : tween(t, c.out, c.out + HEAD.outFor, ease.inOutCubic);
        const blur = (1 - tween(t, c.at, c.at + HEAD.blurIn, ease.outCubic)) * HEAD.blur + out * HEAD.blur;
        return (
          <div
            key={c.word}
            style={{
              position: "absolute",
              left: 960,
              top: CAPTION.y,
              // (Its way up and out is a transform: a position in the layout moves in whole pixels, and the slow end of the rise showed them.)
              translate: `-50% calc(-50% + ${(rise * HEAD.rise - out * HEAD.rise * 0.8 - (c.lift ? leaving(t, c.out) : 0)).toFixed(3)}px)`,
              opacity: show * (1 - out),
              // Level text is drawn on whole pixels, and the slow end of the rise showed the steps. A tilt of a few thousandths of a degree
              // lets it stand between them. A caption that takes over from a grid headline has no rise, and needs that headline's own pixels.
              rotate: c.from === undefined ? "0.004deg" : undefined,
              filter: blur > 0.05 ? `blur(${blur}px)` : undefined,
              whiteSpace: "nowrap",
              fontFamily: FONT,
              fontVariationSettings: '"opsz" 32',
              fontSize: CAPTION.size,
              lineHeight: 1.1,
              letterSpacing: "-0.035em",
            }}
          >
            <span style={{ fontWeight: 700, color: ACCENT_INK }}>{c.word}</span>
            <span style={{ fontWeight: 560, color: INK }}> {c.rest}</span>
          </div>
        );
      })}
  </>
);

export type HintItem = {
  at: number;
  out: number;
  keys?: string[];
  label: string;
  presses?: number[];
  /** Keys that are held: down from, up at. */
  holds?: [number, number][];
  /** The chip's shadow strength, 0..1 (default 1). Shape and Move use a lighter one. */
  shadow?: number;
};

/** The modifier and Return symbols, drawn (they are not in the Inter subset). */
const GLYPHS: Record<string, string> = {
  "⌃": "M5 14 L12 7 L19 14",
  "⌥": "M3 7 H8.5 L15.5 18 H21 M14.5 7 H21",
  "⇧": "M12 4 L20 13 H15.6 V20 H8.4 V13 H4 Z",
  "⌘": "M9 9 H15 V15 H9 Z M9 9 V6.5 A2.5 2.5 0 1 0 6.5 9 Z M15 9 H17.5 A2.5 2.5 0 1 0 15 6.5 Z M15 15 V17.5 A2.5 2.5 0 1 0 17.5 15 Z M9 15 H6.5 A2.5 2.5 0 1 0 9 17.5 Z",
  "↩": "M19 6 V11.5 A3.5 3.5 0 0 1 15.5 15 H6 M10 11 L6 15 L10 19",
};

/**
 * A light keycap: white with a hairline edge and a lip under it that flattens as the key goes down;
 * a pressed key takes the accent (the old dark cap glowed blue; on the light chip a glow would read
 * as a coloured halo, so the cap itself tints instead).
 */
export const Keycap: React.FC<{ label: string; press: number; size: number }> = ({ label, press, size }) => (
  <div
    style={{
      minWidth: size,
      height: size,
      padding: `0 ${size * 0.26}px`,
      boxSizing: "border-box",
      borderRadius: size * 0.26,
      background: press > 0.01 ? `color-mix(in srgb, ${ACCENT_INK} ${Math.round(press * 100)}%, #FFFFFF)` : "#FFFFFF",
      boxShadow: `inset 0 0 0 1px rgba(0,0,0,${0.1 * (1 - press)}), 0 ${3.5 * (1 - press)}px 0 rgba(0,0,0,0.16), 0 1px 2px rgba(0,0,0,0.1)`,
      translate: `0 ${press * 3.5}px`,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      fontSize: size * 0.5,
      fontWeight: 620,
      color: press > 0.5 ? "#FFFFFF" : INK,
    }}
  >
    {GLYPHS[label] ? (
      <svg width={size * 0.56} height={size * 0.56} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" strokeLinejoin="round" style={{ display: "block" }}>
        <path d={GLYPHS[label]} />
      </svg>
    ) : (
      label
    )}
  </div>
);

/** A chip's middle (frame px), its height, and where it is at time t: it springs up into its place and sinks a little as it goes. */
export const HINT = { y: 982, h: 90 };
export const hintPose = (t: number, h: { at: number; out: number }) => {
  const p = spr(t, h.at, S.ui);
  const q = tween(t, h.out, h.out + 10, ease.inOutCubic);
  return { show: clamp(p * 1.8) * (1 - q), dy: (1 - clamp(p, 0, 1.08)) * 44 + q * 18, scale: 0.93 + 0.07 * clamp(p, 0, 1.05) };
};

/**
 * One chip near the bottom of the frame: what to do right now, with its keys. A plate of clear glass
 * (glass.tsx) on a soft
 * neutral shadow, 5 % larger than the old cut's chip. Its shadow is a layer of its own, so the glass
 * never bends it.
 */
export const Hints: React.FC<{ t: number; items: HintItem[]; y?: number }> = ({ t, items, y = HINT.y }) => (
  <>
    {items
      .filter((h) => t >= h.at - 1 && t < h.out + 14)
      .map((h) => {
        const { show, dy, scale } = hintPose(t, h);
        const held = [...(h.presses ?? []).map((k) => [k, k + 4]), ...(h.holds ?? [])];
        const press = Math.max(0, ...held.map(([down, up]) => (t < down ? 0 : spr(t, down, { w: 44, z: 0.7 }) * (1 - spr(t, up, S.ui)))));
        return (
          <div key={h.at} style={{ position: "absolute", left: 0, right: 0, top: y, translate: "0 -50%", display: "flex", justifyContent: "center", fontFamily: FONT, zIndex: 20 }}>
            <div style={{ position: "relative", translate: `0 ${dy}px`, scale: String(scale) }}>
              <div style={{ position: "absolute", inset: 0, borderRadius: 45, boxShadow: "0 18px 40px rgba(0,0,0,0.16), 0 3px 10px rgba(0,0,0,0.10)", opacity: show * (h.shadow ?? 1) }} />
              <Glass id={`hint-${Math.round(h.at * 10)}`} height={HINT.h} padding={h.keys ? "0 36px 0 18px" : "0 38px"} gap={14} show={show}>
                {h.keys?.map((k, i) => <Keycap key={i} label={k} press={clamp(press)} size={57} />)}
                <div style={{ position: "relative", fontSize: 40, fontWeight: 600, letterSpacing: "-0.014em", color: INK, whiteSpace: "nowrap", marginLeft: h.keys ? 9 : 0 }}>{h.label}</div>
              </Glass>
            </div>
          </div>
        );
      })}
  </>
);

/**
 * The pointer on its own layer, kept a readable size whatever the zoom (the old cut's `Ptr`). A press
 * (`pressed`, 0..1, from `pointerPath(...).press`) scales the arrow down by 14 % about its tip (Desktop
 * Kit's press; the shared arrow does 8 % of it, this wrapper the rest); a release that springs back
 * past rest (`pressed` a little below 0) makes it a hair larger for a frame or two.
 */
/** `within`: the display it is on, which cuts it off at its edge as a real one does. */
export const Ptr: React.FC<{ x: number; y: number; zoom: number; clicks?: number[]; pressed?: number; opacity?: number; z?: number; within?: { x: number; y: number; w: number; h: number } }> = ({ x, y, zoom, clicks, pressed = 0, opacity = 1, z = 9, within }) => {
  if (opacity <= 0.001) return null;
  const arrow = (
    <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transformOrigin: `${x}px ${y}px`, scale: Math.abs(pressed) > 1e-4 ? String(1 - 0.065 * pressed) : undefined }}>
      <Pointer x={x} y={y} clicks={clicks} pressed={pressed} opacity={opacity} size={clamp(1.5 / Math.sqrt(zoom), 1, 1.7)} />
    </div>
  );
  return (
    <Layer z={z}>
      {within ? (
        <div style={{ position: "absolute", left: within.x, top: within.y, width: within.w, height: within.h, overflow: "hidden" }}>
          <div style={{ position: "absolute", left: -within.x, top: -within.y }}>{arrow}</div>
        </div>
      ) : (
        arrow
      )}
    </Layer>
  );
};

// ---------------------------------------------------------------- the pointer's path (shared)

type Pt = { x: number; y: number };
/**
 * A key of the pointer's path, the old cut's `glide2` key (lib/motion.ts, K2), so its paths port
 * unchanged: `[t, x, y]` passes through (x, y) at t without stopping; `[t, x, y, true]` is at rest
 * there at t (a stop). The first and last keys are stops. Desk points, film T.
 */
export type PtrKey = [t: number, x: number, y: number, stop?: boolean];
/** A press: the button goes down at `down` and comes up at `up` (T). A click is a short span (3 T), a drag a long one. */
export type PressSpan = [down: number, up: number];

export type PointerPath = {
  /** Where the pointer is at time t. Continuous in fractional T (the motion blur samples sub-frames). */
  at: (t: number) => Pt;
  /** How far the button is down, 0..1 (a release springs back a little past 0). Pass it to `Ptr`'s `pressed` and to whatever is pressed. */
  press: (t: number) => number;
  /** The press times (for `Ptr`'s `clicks`). */
  clicks: number[];
};

const TRAVEL = bezier(0.32, 0, 0.14, 1);

/**
 * The pointer's path for every v5 chapter: it moves as a hand moves a mouse.
 *
 *   const P = pointerPath(keys, presses);
 *   <Ptr x={P.at(t).x} y={P.at(t).y} zoom={zoom} pressed={P.press(t)} />
 *
 * Between keys it is the old cut's `glide2` (Hermite curves through the keys, zero speed at stops), so
 * a path of through-keys flows exactly as it did. What changes is a move from one stop straight to
 * the next, which glide2 drew as a ruler line at a symmetric speed. That move now behaves like Desktop
 * Kit's cursor (`cursorAt`; its frames are 30 fps, so its constants are T):
 * - it waits where it is until it has to leave, then travels for 8 + distance/55 T (or the whole gap
 *   if that is shorter), leaving briskly and settling long into its target (bezier 0.32, 0, 0.14, 1);
 * - it bows sideways by 7 % of the distance (at most 38 pt), on the side a wrist takes: upward for a
 *   sideways move, to the right for a steep one;
 * - a long move (over 260 pt) runs a few points past its target and comes back, as a hand corrects.
 * Put the stop before a press a few T ahead of it (the old cut used 5 to 8): the pointer has arrived
 * and hesitates before it clicks.
 *
 * The press springs down (no overshoot) and comes back up on a looser spring that passes rest a
 * little: the arrow shrinks 14 % (Ptr) and the thing under it is pressed by the same value.
 */
export function pointerPath(keys: PtrKey[], presses: PressSpan[] = []): PointerPath {
  const ts = keys.map((k) => k[0]);
  const xs = keys.map((k) => k[1]);
  const ys = keys.map((k) => k[2]);
  const n = keys.length;
  const isStop = (i: number) => i === 0 || i === n - 1 || !!keys[i][3];
  const flow = (t: number) => glide2(t, keys);
  const at = (t: number): Pt => {
    if (t <= ts[0]) return { x: xs[0], y: ys[0] };
    if (t >= ts[n - 1]) return { x: xs[n - 1], y: ys[n - 1] };
    let i = 0;
    while (i < n - 2 && t > ts[i + 1]) i++;
    if (!(isStop(i) && isStop(i + 1))) return flow(t);
    const a = { x: xs[i], y: ys[i] };
    const b = { x: xs[i + 1], y: ys[i + 1] };
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const d = Math.hypot(dx, dy);
    if (d < 0.5) return a;
    const dur = Math.min(ts[i + 1] - ts[i], 8 + d / 55);
    const leave = ts[i + 1] - dur;
    if (t <= leave) return a;
    const u = (t - leave) / dur;
    const e = TRAVEL(u);
    // The normal on the wrist's side: upward for a sideways move, to the right for a steep one.
    let nx = -dy / d;
    let ny = dx / d;
    if (Math.abs(dx) >= Math.abs(dy) ? ny > 0 : nx < 0) {
      nx = -nx;
      ny = -ny;
    }
    const bow = Math.sin(Math.PI * e) * Math.min(0.07 * d, 38);
    // Past the target by about 1 % near the end of the move (where the travel curve has all but
    // arrived), and back: the correction a hand makes.
    const over = d > 260 ? Math.sin(Math.PI * clamp((u - 0.68) / 0.32)) ** 2 * Math.min(0.014 * d, 10) : 0;
    const along = e + over / d;
    return { x: a.x + dx * along + nx * bow, y: a.y + dy * along + ny * bow };
  };
  const down = { w: 42, z: 1 };
  const up = { w: 30, z: 0.55 };
  const press = (t: number) => {
    let p = 0;
    for (const [t0, t1] of presses) {
      if (t < t0) continue;
      const held = spr(Math.min(t, t1), t0, down);
      const v = t < t1 ? held : held * (1 - spr(t, t1, up));
      if (Math.abs(v) > Math.abs(p)) p = v;
    }
    return p;
  };
  return { at, press, clicks: presses.map((p) => p[0]) };
}

/** A press span for a click at `t` (down for 3 T). */
export const click = (t: number): PressSpan => [t, t + 3];

/**
 * Something carried by the pointer between `grab` and `drop` (a window by its title bar, a tab's
 * icon): it has weight. The carried point follows the pointer on a spring (it lags behind a moving
 * pointer by about 1.3 T of travel, as the old cut's `carry`, and sways a little past it when the
 * pointer stops), lifts as it is picked up, and tilts with its sideways speed like a thing held at
 * its top edge (positive = clockwise, for a move to the right).
 *
 * Returns `dx, dy`: the carried thing's offset from where it was grabbed (add it to its rect), `lift`
 * 0..1, and `tilt` in degrees. After `drop` the offset holds and the tilt and lift settle; the scene
 * blends the thing to its target (it knows where that is).
 */
export function carried(pointer: (t: number) => Pt, grab: number, drop: number, opts: { w?: number; z?: number; tilt?: number; maxTilt?: number } = {}) {
  const w = opts.w ?? 0.85;
  const z = opts.z ?? 0.55;
  const k = opts.tilt ?? 0.13;
  const max = opts.maxTilt ?? 3.4;
  const g = pointer(grab);
  const cache = new Map<number, { x: number; y: number; vx: number; vy: number }>();
  /** The follower's state at time t (semi-implicit Euler from the grab, 0.25 T steps, a last partial step so it is continuous in t). */
  const state = (t: number) => {
    const key = Math.round(t * 1000);
    const hit = cache.get(key);
    if (hit) return hit;
    const h = 0.25;
    let x = 0, y = 0, vx = 0, vy = 0;
    let time = grab;
    const end = Math.min(t, drop + 40);
    const step = (dt: number) => {
      const p = pointer(Math.min(time + dt, drop));
      const tx = p.x - g.x;
      const ty = p.y - g.y;
      vx += (w * w * (tx - x) - 2 * z * w * vx) * dt;
      vy += (w * w * (ty - y) - 2 * z * w * vy) * dt;
      x += vx * dt;
      y += vy * dt;
      time += dt;
    };
    while (time + h <= end) step(h);
    if (end - time > 1e-6) step(end - time);
    const s = { x, y, vx, vy };
    if (cache.size > 64) cache.clear();
    cache.set(key, s);
    return s;
  };
  return (t: number) => {
    if (t <= grab) return { dx: 0, dy: 0, lift: 0, tilt: 0 };
    const s = state(t);
    const lift = t < drop ? spr(t, grab, S.ui) : spr(drop, grab, S.ui) * (1 - spr(t, drop, S.soft));
    const tilt = clamp(s.vx * k, -max, max) * (t < drop ? clamp(lift * 1.4) : 1 - spr(t, drop, { w: 16, z: 0.6 }));
    return { dx: s.x, dy: s.y, lift, tilt };
  };
}
