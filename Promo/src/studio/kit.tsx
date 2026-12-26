import React from "react";
import { FONT } from "../theme";
import { clamp, ease, S, spr, tween, type SpringCfg } from "../lib/motion";
import { Window, type WinProps } from "../stage/Window";
import { WINDOW_RADIUS } from "../lib/layout";
import { RealLook, useLook } from "../explore/real/look";
import { usePal } from "../explore/real/mac";
import { FRAME } from "./timeline";
import { CAPTION_LINE, CAPTION_PX, CAPTION_TRAVEL, easeIn, easeInOut, easeOut, HINT_H, HINT_PLACE, HINT_Y, SIDE_BOX, type CaptionCue } from "./camera";

// Shared pieces of the studio cut: the flat stand-in for the old 3D layers, the chapter caption,
// the hint chip, the pointer and the snap ring. Forked from src/launch/kit.tsx.

// ---------------------------------------------------------------- colours (light studio)

/** Caption text: near black, 13.6:1 on the backdrop (#E7E5E6). */
export const INK = "#1C1C1E";
/**
 * The one accent: Multisway's blue600 (#3D70D6) darkened until it reads on the light backdrop:
 * 5.4:1 on #E7E5E6 and 4.65:1 on a darker one (#D6D5D6).
 */
export const ACCENT_INK = "#2856B5";
/** Secondary text on the backdrop (the credit line): 7.2:1 on #E7E5E6. */
export const MUTED_INK = "#4A4A4F";

// ---------------------------------------------------------------- motion inside the screens
//
// One motion language for everything that moves inside a screen (windows, tabs, pills, menus, zone
// highlights, the pointer, the fingertip). Every value is a finite curve of time: it starts on its
// key, ends on a known T and is then exactly at rest, so it draws the same pixels in every later frame.
//
// Why no springs inside the screens: the one-frame pops at 39.58 s (and in the pill at
// 15.1 s) were springs with overshoot. Where the value turns round (the top of the overshoot, or each
// small wobble round its rest) frame n differs from n-1 and n+1 while those two agree, and the text
// under that scale or offset rasterises differently in that one frame: a pop by construction. A
// critically damped spring never turns round but only approaches rest, so it was cut off by a value
// threshold (the old `settle`), which is a jump of eps x travel (1.5 px on an 800 pt move).
//
//   what                                   curve   duration (T = 1/34 s; beat = 15 T)
//   ------------------------------------   -----   -----------------------------------------------
//   travel: window to a zone, layout       IO      TRAVEL 15 (0.44 s)
//     change, tab to a zone, return
//   step: fan step, pill expand/collapse,  IO      STEP 11 (0.32 s), on beats 15 T apart: 4 T rest
//     tab/pill style change, split
//   land: a carried window released into   OUT     LAND 12 (0.35 s); starts with the hand's speed
//     its zone, a snapped window seating
//   open: a window opening                 OUT     OPEN 12 (0.35 s): from the Dock (bottom centre),
//     (open.tsx, `windowOpen`)                       35 % of the way, scale 0.8 -> 1; in these
//                                                    scenes opaque from its first frame (`shownFrom`)
//   arrive: a window that becomes the      IO      LAND 12: travels and resizes from where it came
//     front of a stack (`arrive`)                    from (a tab, a dropped icon, behind its stack)
//                                                    into its frame, opaque, over the one it covers;
//                                                    content laid out once at the final size
//   swap: a tab switch (click, tap, key,   -       instant, as macOS does: the chosen window is in
//     Return in the picker)                          front from the frame boundary just after the press
//                                                    (`cutAt(at + 0.5)`); the tab bar answers in the same
//                                                    frame (selection on the tab, `pressed` darkening).
//                                                    No reveal, no dissolve. (`iris` is kept, unused.)
//   intro: a chapter's opening beat        IO      INTRO 27 (0.79 s), centred on the chapter's apex
//                                                    (switch.tsx, shape.tsx, move.tsx: `INTRO`)
//   cut: anything that changes in one      -       on a frame boundary (`cutAt`), never inside a
//     step (focus, menu bar, a re-layout)            frame's shutter, so no frame blends two states
//   enter: menu, pill, highlight           IO      ENTER 9 (0.26 s): fade 0 -> 1, scale 0.96 -> 1
//     (translucent overlays only; never a whole window over another)
//   exit (always faster than the enter)    IO      EXIT 6 (0.18 s): fade 1 -> 0, scale 1 -> 0.98
//   lift: window/tab picked up             IO      LIFT 6
//   press: pointer button, fingertip       IO      PRESS: 1 T down, held, 1.5 T up (4-6 frames)
//   answer: selection, focus, hover        -       within 1 frame of the press (a step or 2 T fade)
//   pointer travel                         IO      on a slight arc; 0.45 s for a short hop, longer
//                                                  with distance (ptrPath)
//
// IO is the film's curve, cubic-bezier(0.42, 0, 0.58, 1). OUT is its second half,
// cubic-bezier(0, 0, 0.58, 1): it leaves at the speed the motion already has and settles with the
// same tail as IO, for things that land. No overshoot anywhere: the app does not bounce windows.

/** A cubic-bezier(x1, y1, x2, y2) easing (CSS's), solved for x by Newton with a bisection fallback. */
export function bezier(x1: number, y1: number, x2: number, y2: number): (x: number) => number {
  const cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx;
  const cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by;
  const X = (u: number) => ((ax * u + bx) * u + cx) * u;
  return (x: number) => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;
    let u = x;
    for (let i = 0; i < 8; i++) {
      const d = (3 * ax * u + 2 * bx) * u + cx;
      if (Math.abs(d) < 1e-9) break;
      u -= (X(u) - x) / d;
    }
    if (!(u >= 0 && u <= 1) || Math.abs(X(u) - x) > 1e-9) {
      let lo = 0, hi = 1;
      for (let i = 0; i < 60; i++) {
        u = (lo + hi) / 2;
        if (X(u) < x) lo = u;
        else hi = u;
      }
    }
    return ((ay * u + by) * u + cy) * u;
  };
}

/** The film's curve for everything that travels. */
export const IO = bezier(0.42, 0, 0.58, 1);
/** Its landing half: leaves with speed, settles like IO. */
export const OUT = bezier(0, 0, 0.58, 1);

/** The durations of the table above (T). */
export const DUR = { TRAVEL: 15, STEP: 11, LAND: 12, ENTER: 9, EXIT: 6, LIFT: 6, REVEAL: 5, INTRO: 27 } as const;

/**
 * The frame boundary nearest `t` (T): (k + 1/2) frames. A frame's sub-frame samples span 1/6 frame
 * either side of its centre (blur.tsx), so a value that switches at a boundary is the same in every
 * sample of a frame: the change is one clean cut between two frames, never a blend of two states.
 */
export const cutAt = (t: number) => (Math.round(t / FRAME - 0.5) + 0.5) * FRAME;

/**
 * 1 from the first frame boundary at or after `at`, 0 before: a window that enters is opaque from its
 * first frame (no translucent stage, no opacity ramp).
 */
export const shownFrom = (t: number, at: number) => (t >= openedAt(at) ? 1 : 0);
/** The frame boundary from which a window opened at `at` is shown (and takes the focus and menu bar). */
export const openedAt = (at: number) => cutAt(at + FRAME / 2);

/**
 * A row of highlights that runs along `n` tabs (the opening's count, a chapter intro's ripple): tab i
 * lights at from + i * stagger over 3 T (IO) and goes over the next 9 T. Values by tab index, 0..1.
 */
export const ripple = (t: number, from: number, n: number, stagger = 3): number[] =>
  Array.from({ length: n }, (_, i) => {
    const at = from + i * stagger;
    return Math.max(0, Math.min(go(t, at, 3), 1 - go(t, at + 3, 9)));
  });
/**
 * The tab switch's reveal: a mask for the incoming window (in its own points, its top-left at
 * `rect`'s), a disc grown from (cx, cy) on OUT over REVEAL with a 14 pt soft edge, until it covers
 * the window and its shadow. Undefined once done (no mask), "none" before it starts (hidden).
 */
export function iris(t: number, at: number, cx: number, cy: number, rect: Rect, dur: number = DUR.REVEAL): string | undefined {
  if (t >= at + dur) return undefined;
  const x = cx - rect.x;
  const y = cy - rect.y;
  const far = Math.max(Math.hypot(x, y), Math.hypot(rect.w - x, y), Math.hypot(x, rect.h - y), Math.hypot(rect.w - x, rect.h - y)) + 90;
  const F = 14;
  const r = F + (far - F) * OUT((t - at) / dur);
  if (t < at) return "linear-gradient(transparent, transparent)";
  return `radial-gradient(circle at ${x}px ${y}px, #000 ${Math.max(0, r - F)}px, transparent ${r}px)`;
}

/**
 * A window that becomes the front of a stack by arriving from somewhere (`from`: the tab or icon it
 * was dragged as, or its place behind the stack) into `to`: it travels and resizes on IO over LAND,
 * opaque, its content laid out once at `to`'s size and scaled with the frame (so nothing re-lays out
 * mid-move), exactly at `to` and scale 1 at the end. Use with Win's `layout`/`fit: "scale"`.
 */
export function arrive(t: number, at: number, from: Rect, to: Rect, dur: number = DUR.LAND): Rect {
  // IO, not OUT: the hand is at rest when it lets go (a stop of its path), and OUT's first frame grew
  // the window by a third of its size, smearing its edges into a translucent card.
  const k = go(t, at, dur);
  return { x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k, w: from.w + (to.w - from.w) * k, h: from.h + (to.h - from.h) * k };
}

/**
 * The size a window's content is laid out at while its frame moves from `from` to `to` over
 * [t0, t0 + dur] (or its text would re-wrap every few frames as the frame sweeps). Only the width is
 * held (text wraps by width only); the height is the frame's own (h: 0, see `Win`), so a chat's
 * toolbar and composer stay on its edges and its messages slide, as a real window resizes.
 * The width is laid out once: a growing one at its final size from the first moving frame (the
 * frame's edge then uncovers it), a shrinking one at its first size until 85 % of the move (the edge
 * covers it) and then at its final size, so the one re-wrap falls in the last, slow frames of the
 * move, on a frame boundary (`Win` scales the content up by the last few points still to go, so no
 * strip of background shows at the edge). Before and after: the frame's.
 */
export function layoutFor(t: number, t0: number, dur: number, from: { w: number; h: number }, to: { w: number; h: number }): { w: number; h: number } | undefined {
  const start = cutAt(t0 + FRAME / 2);
  if (t < start || t >= t0 + dur) return undefined;
  const late = t >= cutAt(t0 + 0.85 * dur);
  if (Math.abs(to.w - from.w) < 0.5) return undefined;
  return { w: to.w >= from.w ? to.w : late ? to.w : from.w, h: 0 };
}

/** 0 -> 1 over [t0, t0 + dur] on IO; exactly 0 before and exactly 1 after. */
export const go = (t: number, t0: number, dur: number = DUR.TRAVEL) => IO(dur <= 0 ? (t >= t0 ? 1 : 0) : (t - t0) / dur);
/** 0 -> 1 over [t0, t0 + dur] on OUT (a landing). */
export const land = (t: number, t0: number, dur: number = DUR.LAND) => OUT((t - t0) / dur);
/** Goes to 1 at `on` and back to 0 at `off` (each over its own duration, IO). */
export const span = (t: number, on: number, off: number, din: number = DUR.ENTER, dout: number = DUR.EXIT) => Math.min(go(t, on, din), 1 - go(t, off, dout));

/** A value stepped through [t, value] keys, each change on IO over `dur`, continuous at every key. */
export function steps(t: number, keys: [number, number][], dur: number = DUR.STEP): number {
  let v = keys[0][1];
  for (let i = 1; i < keys.length; i++) {
    const [at, to] = keys[i];
    if (t < at) break;
    v = v + (to - v) * go(t, at, dur);
  }
  return v;
}

/** An element coming in: fade and a slight scale from 0.96 (the table's enter). */
export const enterOf = (t: number, at: number, dur: number = DUR.ENTER) => {
  const p = go(t, at, dur);
  return { opacity: p, scale: 0.96 + 0.04 * p, p };
};

/** A press held from t0 to t1: 1 T down, 1.5 T up (a click is press(at, at + 2): about 5 frames). */
export const pressOf = (t: number, t0: number, t1: number) => Math.min(go(t, t0, 1), 1 - go(t, t1, 1.5));

/**
 * The spring's step response, for the parts drawn in frame space (captions, chips, the title):
 * held at exactly 1 once its envelope (not its value) is within `eps`. An underdamped spring's value
 * passes through 1 on every swing, so a value threshold could hold it for one frame and let it go
 * again; the envelope only shrinks, so once held it stays held.
 */
export const settle = (p: number, eps = 0.002) => (Math.abs(1 - p) < eps ? 1 : p);
export const sp = (t: number, t0: number, cfg: SpringCfg = S.ui) => {
  const s = (t - t0) / 30;
  if (s <= 0) return 0;
  const { w, z } = cfg;
  const envelope = z >= 1 ? Math.exp(-w * s) * (1 + w * s) : Math.exp(-z * w * s) / Math.sqrt(1 - z * z);
  return envelope < 0.002 ? 1 : spr(t, t0, cfg);
};

// ---------------------------------------------------------------- flat layers

/**
 * The old stage drew each layer `z` desk points above the screen in 3D. Here everything is flat:
 * a layer keeps only its place in the stacking order (its z, as a z-index), with no transform.
 */
export const Layer: React.FC<{ z: number; children: React.ReactNode }> = ({ z, children }) => (
  <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, zIndex: Math.round(z * 1000) }}>{children}</div>
);

/** The old layer depth with the explode term dropped: only the order is kept. */
export const depth = (order: number) => order * 0.6;

/**
 * A keyed place in a layer for one window or one bar. The desk's scenes are plain functions called
 * by one component (MacbookScenes in Studio.tsx), and each returns layers of slots keyed by what they
 * show ("L" / "R" layers, "bar-LEFT2", "win-chat", ...). So when one chapter hands over to the next,
 * React keeps the same element for the same tab bar or window instead of unmounting it and mounting
 * a copy (a defect of the old cut). `z` orders slots within their layer.
 */
export const Slot: React.FC<{ z: number; style?: React.CSSProperties; children: React.ReactNode }> = ({ z, style, children }) => (
  <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, zIndex: z, ...style }}>{children}</div>
);

// ---------------------------------------------------------------- chapter caption

/**
 * Caption size (camera.ts, CAPTION_PX: 64 px, cap height about 46 px): the largest that keeps the
 * whole lit screen in the demo framing at about 1460 px wide under it.
 */
export const CAPTION_SIZE = CAPTION_PX;
/**
 * The caption line's centre (its 1.1 line box), from camera.ts, which times the captions against
 * the devices. The ink runs from 28 px above it (cap height) to 42 px below it (descenders): inside
 * the 5 % safe area at the top (with room for the entrance from above), and clear of the lid.
 */
export const CAPTION_Y = CAPTION_LINE.y;
export { CAPTION_TRAVEL };

/**
 * Where a caption is at time `t` and how opaque, from its cue (camera.ts, `CAPTIONS`); null when it
 * is not on screen. Coming in, it travels the second half of the one curve (it arrives moving and
 * comes to rest) while it fades in on the whole curve; going out, the first half (it starts at rest
 * and leaves at speed) while it fades out. No blur, no scale: only the frame's motion blur softens
 * it while it moves.
 */
export function captionMotion(t: number, c: CaptionCue): { dx: number; dy: number; opacity: number } | null {
  if (t < c.in.at || t >= c.out.at + c.out.dur) return null;
  const p = clamp((t - c.in.at) / c.in.dur);
  const q = clamp((t - c.out.at) / c.out.dur);
  const comeIn = (c.in.from === "above" ? -CAPTION_TRAVEL.in : CAPTION_TRAVEL.rise) * (1 - easeOut(p));
  const goOut = easeIn(q);
  const dy = comeIn + (c.out.to === "up" ? -CAPTION_TRAVEL.out : c.out.to === "down" ? CAPTION_TRAVEL.down : 0) * goOut;
  const dx = (c.out.to === "left" ? -CAPTION_TRAVEL.side : c.out.to === "right" ? CAPTION_TRAVEL.side : 0) * goOut;
  return { dx, dy, opacity: easeInOut(p) * (1 - easeInOut(q)) };
}

const captionType: React.CSSProperties = {
  position: "absolute",
  whiteSpace: "nowrap",
  fontFamily: FONT,
  fontVariationSettings: '"opsz" 32',
  fontSize: CAPTION_SIZE,
  lineHeight: 1.1,
  letterSpacing: "-0.03em",
};

/**
 * The chapters' sentences (and the opening question): centred above the display, or, beside the
 * Studio Display, left-aligned in two lines. They never scale with the camera.
 */
export const Header: React.FC<{ t: number; cues: CaptionCue[] }> = ({ t, cues }) => (
  <>
    {cues
      .filter((c) => c.kind !== "title")
      .map((c) => {
        const m = captionMotion(t, c);
        if (!m) return null;
        const word = c.item.word ? <span style={{ fontWeight: 700, color: ACCENT_INK }}>{c.item.word}</span> : null;
        const rest = <span style={{ fontWeight: c.kind === "question" ? 640 : 560, color: INK }}>{c.item.rest}</span>;
        if (c.layout === "side") {
          return (
            <div key={c.id} style={{ ...captionType, left: SIDE_BOX.x, top: SIDE_BOX.y, translate: `${m.dx}px ${m.dy}px`, opacity: m.opacity }}>
              <div>{word}</div>
              <div>{rest}</div>
            </div>
          );
        }
        return (
          <div key={c.id} style={{ ...captionType, left: 960, top: CAPTION_Y, translate: `calc(-50% + ${m.dx}px) calc(-50% + ${m.dy}px)`, opacity: m.opacity }}>
            {word}
            {word ? " " : null}
            {rest}
          </div>
        );
      })}
  </>
);

// ---------------------------------------------------------------- hint chip

export type HintItem = { at: number; out: number; keys?: string[]; label: string; presses?: number[] };

/**
 * The modifier and Return symbols, drawn here: they are not in the Inter subset, and a missing glyph
 * would be filled in from a system font.
 */
const GLYPHS: Record<string, string> = {
  "⌃": "M5 14 L12 7 L19 14",
  "⌥": "M3 7 H8.5 L15.5 18 H21 M14.5 7 H21",
  "⇧": "M12 4 L20 13 H15.6 V20 H8.4 V13 H4 Z",
  "⌘": "M9 9 H15 V15 H9 Z M9 9 V6.5 A2.5 2.5 0 1 0 6.5 9 Z M15 9 H17.5 A2.5 2.5 0 1 0 15 6.5 Z M15 15 V17.5 A2.5 2.5 0 1 0 17.5 15 Z M9 15 H6.5 A2.5 2.5 0 1 0 9 17.5 Z",
  "↩": "M19 6 V11.5 A3.5 3.5 0 0 1 15.5 15 H6 M10 11 L6 15 L10 19",
};

/**
 * A keycap on the dark chip: a light translucent cap with a hairline edge and a 2 px lip under it
 * (the lip flattens as the key is pressed), the glyph in white.
 */
const Keycap: React.FC<{ label: string; press: number; size: number }> = ({ label, press, size }) => (
  <div
    style={{
      minWidth: size,
      height: size,
      padding: `0 ${size * 0.26}px`,
      boxSizing: "border-box",
      borderRadius: size * 0.24,
      background: `rgba(255,255,255,${0.17 + 0.1 * press})`,
      boxShadow: `inset 0 0 0 1px rgba(255,255,255,0.16), 0 ${2 * (1 - press)}px 0 rgba(0,0,0,0.45)`,
      translate: `0 ${press * 2}px`,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      fontSize: size * 0.5,
      fontWeight: 620,
      color: "#FFFFFF",
    }}
  >
    {GLYPHS[label] ? (
      <svg width={size * 0.66} height={size * 0.66} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.3} strokeLinecap="round" strokeLinejoin="round" style={{ display: "block" }}>
        <path d={GLYPHS[label]} />
      </svg>
    ) : (
      label
    )}
  </div>
);

const CHIP = { w: 17, z: 1 };
/** The chip's size (frame px): HINT_H tall (about 58 % of the old cut's 86 px chip), keys and type in proportion. */
const CHIP_SIZE = { h: HINT_H, key: 32, type: 22, rise: 8, sink: 6 };
/**
 * The chip's fill: the old cut's dark glass, without its backdrop blur (a backdrop filter does not
 * average cleanly over the motion blur's samples), a little denser instead, so white type reads over
 * the light windows and the dark wallpaper alike.
 */
const CHIP_FILL = "rgba(20,25,36,0.84)";

/**
 * One chip over the bottom of the MacBook's lit screen in the demo framing (camera.ts, `HINT_Y`;
 * `HINT_PLACE` moves a chip whose own action passes under that place): what to do right now, with
 * its keys. Secondary to the action, so small. Shown only while the camera rests on the demo
 * (camera.ts, `fitToRests`). It moves and fades but is never filtered.
 */
export const Hints: React.FC<{ t: number; items: HintItem[]; y?: number }> = ({ t, items, y = HINT_Y }) => (
  <>
    {items
      .filter((h) => t >= h.at - 1 && t < h.out + 14)
      .map((h) => {
        // Critically damped, held at rest: with the old cut's overshoot (S.ui) the chip turned round
        // a fraction of a pixel past its rest, and one glyph of its label flipped between pixel
        // positions for one frame (seen at bar 28).
        const p = settle(spr(t, h.at, CHIP), 0.01);
        const q = tween(t, h.out, h.out + 10, ease.inOutCubic);
        // The motion table's press: 1 T down, held, 1.5 T up (no spring, so the cap never turns round).
        const press = Math.max(0, ...(h.presses ?? []).map((k) => pressOf(t, k, k + 3)));
        const show = clamp(p * 1.8) * (1 - q);
        const H = CHIP_SIZE.h;
        const place = HINT_PLACE[h.label] ?? {};
        return (
          <div key={h.at} style={{ position: "absolute", left: (place.x ?? 960) - 960, width: 1920, top: place.y ?? y, translate: "0 -50%", display: "flex", justifyContent: "center", fontFamily: FONT, zIndex: 20 }}>
            <div style={{ position: "relative", translate: `0 ${(1 - clamp(p, 0, 1.08)) * CHIP_SIZE.rise + q * CHIP_SIZE.sink}px`, scale: String(0.93 + 0.07 * clamp(p, 0, 1.05)) }}>
              <div style={{ position: "absolute", inset: 0, borderRadius: H / 2, boxShadow: "0 8px 22px rgba(0,0,0,0.26), 0 2px 5px rgba(0,0,0,0.18)", opacity: show }} />
              <div
                style={{
                  position: "relative",
                  display: "flex",
                  alignItems: "center",
                  gap: 7,
                  height: H,
                  padding: h.keys ? `0 ${H * 0.42}px 0 ${(H - CHIP_SIZE.key) / 2}px` : `0 ${H * 0.44}px`,
                  borderRadius: H / 2,
                  background: CHIP_FILL,
                  boxShadow: "inset 0 0 0 1px rgba(255,255,255,0.14), inset 0 1px 0 rgba(255,255,255,0.10)",
                  opacity: show,
                }}
              >
                {h.keys?.map((k, i) => <Keycap key={i} label={k} press={press} size={CHIP_SIZE.key} />)}
                <div style={{ fontSize: CHIP_SIZE.type, fontWeight: 580, letterSpacing: "-0.01em", color: "#F4F6FA", whiteSpace: "nowrap", marginLeft: h.keys ? 5 : 0 }}>{h.label}</div>
              </div>
            </div>
          </div>
        );
      })}
  </>
);

// ---------------------------------------------------------------- pointer and pulses

/** The pointer's height in the output frame, px (3.7 % of its height). */
export const POINTER_PX = 40;
/** The old cut's desk px per point at zoom 1 (Studio.tsx passes zoom = desk scale / this). */
const ZOOM_BASE = 1536 / 1440;
/** The arrow's drawn height in its own px at size 1 (path 0.9..16.1 of a 17-unit, 34 px box, plus outline). */
const ARROW_H = 32.4;

/** The pointer's scale in desk points for a scene's `zoom` (also for things drawn beside it). */
export const ptrScale = (zoom: number) => POINTER_PX / (ARROW_H * zoom * ZOOM_BASE);

/**
 * The macOS arrow, black with a white outline, on its own layer. Drawn in desk points but sized so
 * it is always POINTER_PX tall in the frame, whatever the camera does (it is an overlay,
 * not part of the zoomed picture). A press shrinks it slightly; there is no click ring (macOS has
 * none: the interface's answer is the feedback).
 */
export const Ptr: React.FC<{ x: number; y: number; zoom: number; clicks?: number[]; pressed?: number; opacity?: number; z?: number }> = ({ x, y, zoom, pressed = 0, opacity = 1, z = 9 }) => {
  if (opacity <= 0.001) return null;
  const size = ptrScale(zoom);
  return (
    <Layer z={z}>
      <div style={{ position: "absolute", left: x, top: y, zIndex: 3000, opacity, pointerEvents: "none", scale: String(size), transformOrigin: "0 0" }}>
        <svg width="26" height="34" viewBox="0 0 13 17" style={{ position: "absolute", left: -2, top: -1, scale: String(1 - 0.1 * pressed), transformOrigin: "2px 1px", filter: "drop-shadow(0 1.5px 2.5px rgba(0,0,0,0.38))" }}>
          <path d="M1.2 0.9v13.2l3.2-3.1 2.3 5.2 2.1-0.9-2.2-5.1h4.5z" fill="#000000" stroke="#FFFFFF" strokeWidth={1} strokeLinejoin="round" />
        </svg>
      </div>
    </Layer>
  );
};

// ---------------------------------------------------------------- the pointer's path

type Pt = { x: number; y: number };
/** A key of a path: [t, x, y, rest]. `rest` (and the first and last key) is a stop. */
export type PathKey = [t: number, x: number, y: number, rest?: boolean];

/**
 * A hand's path through keys. From one stop to the next the pointer
 * travels on IO, so it starts and stops softly; keys between two stops are only waypoints of the
 * shape (a Catmull-Rom curve through them, travelled at the run's one IO pace). A move with no
 * waypoint bows slightly off the straight line, as a wrist does: 7 % of its length, at most 34 pt,
 * always bulging upward (or to the right for a vertical move). Arc length is tabulated, so the speed
 * along the curve follows IO exactly.
 */
export function ptrPath(keys: PathKey[]): (t: number) => Pt {
  const stops = keys.map((k, i) => i === 0 || i === keys.length - 1 || !!k[3]).map((s, i) => (s ? i : -1)).filter((i) => i >= 0);
  type Run = { t0: number; t1: number; table: Pt[]; len: number[] };
  const runs: Run[] = [];
  for (let r = 0; r < stops.length - 1; r++) {
    const a = stops[r];
    const b = stops[r + 1];
    const pts: Pt[] = keys.slice(a, b + 1).map((k) => ({ x: k[1], y: k[2] }));
    const n = 64;
    const table: Pt[] = [];
    if (pts.length === 2) {
      const [p, q] = pts;
      const dx = q.x - p.x;
      const dy = q.y - p.y;
      const d = Math.hypot(dx, dy);
      let nx = d > 0 ? -dy / d : 0;
      let ny = d > 0 ? dx / d : 0;
      if (Math.abs(ny) > 0.3 ? ny > 0 : nx < 0) {
        nx = -nx;
        ny = -ny;
      }
      const bow = Math.min(0.07 * d, 34);
      const c = { x: (p.x + q.x) / 2 + nx * bow, y: (p.y + q.y) / 2 + ny * bow };
      for (let i = 0; i <= n; i++) {
        const u = i / n;
        table.push({ x: (1 - u) ** 2 * p.x + 2 * u * (1 - u) * c.x + u * u * q.x, y: (1 - u) ** 2 * p.y + 2 * u * (1 - u) * c.y + u * u * q.y });
      }
    } else {
      // Centripetal Catmull-Rom through the points (knots spaced by the square root of the chord):
      // with segments of very different lengths a uniform spline loops or overshoots its points,
      // the centripetal one does not. The ends are extended by reflection.
      const P = [{ x: 2 * pts[0].x - pts[1].x, y: 2 * pts[0].y - pts[1].y }, ...pts, { x: 2 * pts[pts.length - 1].x - pts[pts.length - 2].x, y: 2 * pts[pts.length - 1].y - pts[pts.length - 2].y }];
      const segs = pts.length - 1;
      const knot = (a0: Pt, a1: Pt) => Math.max(1e-3, Math.sqrt(Math.hypot(a1.x - a0.x, a1.y - a0.y)));
      const lerpP = (a0: Pt, a1: Pt, t0: number, t1: number, tt: number): Pt => {
        const f = (tt - t0) / (t1 - t0);
        return { x: a0.x + (a1.x - a0.x) * f, y: a0.y + (a1.y - a0.y) * f };
      };
      for (let i = 0; i <= n; i++) {
        const g = (i / n) * segs;
        const k = Math.min(segs - 1, Math.floor(g));
        const u = g - k;
        const [p0, p1, p2, p3] = [P[k], P[k + 1], P[k + 2], P[k + 3]];
        const t0 = 0;
        const t1 = t0 + knot(p0, p1);
        const t2 = t1 + knot(p1, p2);
        const t3 = t2 + knot(p2, p3);
        const tt = t1 + (t2 - t1) * u;
        const A1 = lerpP(p0, p1, t0, t1, tt);
        const A2 = lerpP(p1, p2, t1, t2, tt);
        const A3 = lerpP(p2, p3, t2, t3, tt);
        const B1 = lerpP(A1, A2, t0, t2, tt);
        const B2 = lerpP(A2, A3, t1, t3, tt);
        table.push(lerpP(B1, B2, t1, t2, tt));
      }
    }
    const len = [0];
    for (let i = 1; i < table.length; i++) len.push(len[i - 1] + Math.hypot(table[i].x - table[i - 1].x, table[i].y - table[i - 1].y));
    runs.push({ t0: keys[a][0], t1: keys[b][0], table, len });
  }
  const first = { x: keys[0][1], y: keys[0][2] };
  const last = { x: keys[keys.length - 1][1], y: keys[keys.length - 1][2] };
  return (t: number) => {
    if (t <= keys[0][0]) return first;
    for (const run of runs) {
      if (t > run.t1) continue;
      const total = run.len[run.len.length - 1];
      if (total < 1e-6) return run.table[0];
      const want = IO((t - run.t0) / (run.t1 - run.t0)) * total;
      let i = 1;
      while (i < run.len.length - 1 && run.len[i] < want) i++;
      const f = (want - run.len[i - 1]) / (run.len[i] - run.len[i - 1] || 1);
      const a = run.table[i - 1];
      const b = run.table[i];
      return { x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f };
    }
    return last;
  };
}

/**
 * A window carried by the pointer from `grab` and let go at `drop` (forked from promo/kit's `carry`,
 * which the promo still uses). It moves rigidly with the pointer, as a window dragged by its title
 * bar does (so both are drawn by the same samples and blur alike),
 * lifts on LIFT, and from the drop blends on IO from where it is to `target` over LAND:
 * the blend starts at zero speed while the trailing window still drifts to rest, so its velocity
 * has no step. No tilt: macOS does not rotate a window while it is dragged.
 */
export function carryWin(t: number, start: Rect, pointer: (t: number) => Pt, grab: number, drop: number, target: Rect | null) {
  if (t < grab) return { rect: start, lift: 0 };
  const g = pointer(grab);
  const lag = 0;
  const at = (time: number): Rect => {
    const p = pointer(Math.max(grab, time - lag));
    return { ...start, x: start.x + p.x - g.x, y: start.y + p.y - g.y };
  };
  const lift = Math.min(go(t, grab, DUR.LIFT), 1 - go(t, drop, DUR.LAND));
  if (t < drop || !target) return { rect: at(t), lift };
  const k = go(t, drop, DUR.LAND);
  const r = at(t);
  return { rect: { x: r.x + (target.x - r.x) * k, y: r.y + (target.y - r.y) * k, w: r.w + (target.w - r.w) * k, h: r.h + (target.h - r.h) * k }, lift };
}

type Rect = { x: number; y: number; w: number; h: number };

export type WinOpts = WinProps & {
  /**
   * 0..1: how square the top corners are (1 under a tab bar, 0 a free window). Eased by the scene,
   * so a window that changes between the tab-bar frame and the zone frame rounds its corners as it
   * resizes instead of switching them in one sample. Default: `squareTop`.
   */
  square?: number;
  /**
   * The edge that stays put while the window resizes. The window is laid out at a whole-point size
   * and placed from this edge (see `Win`). "bottom" for a window that grows up into a tab bar's
   * strip (the pill / tab bar change), "top" otherwise.
   */
  anchor?: "top" | "bottom";
  /** 0..1: the shadow's strength (a window tucking in under another lets its shadow go). */
  shadow?: number;
  /**
   * Draw the content under a rotation too small to see (GLIDE), so Skia positions its glyphs at
   * sub-pixel precision in y instead of snapping them to whole device pixels. For a still window
   * whose text a moving neighbour's shadow passes over: there the snapped glyphs ("$" in the sheet,
   * 40.47 s) changed in single motion-blur samples while the shadow's edge crossed them. Measured on
   * a full-resolution slice: the pops go (2 to 0) and the text is as sharp (gradient energy 22.42 /
   * 22.44); promoting a layer instead also removed them but softened the text by 16 %.
   * Default: on for the spreadsheet (its dense columns of figures), off for the others, so no
   * window ever switches between the two ways of drawing text.
   */
  glide?: boolean;
  /**
   * Lay the content out once at this size instead of the frame's (motion table: arrive, and
   * `layoutFor`), so it does not re-wrap while the frame moves. The frame crops it (from the top, or
   * from the bottom with `anchor` "bottom"), or with `fit` "scale" draws it scaled by the frame's width.
   */
  layout?: { w: number; h: number };
  fit?: "crop" | "scale";
  /** A CSS mask over the whole window and its shadow (the tab switch's reveal, `iris`). */
  mask?: string;
};

/**
 * The chat window's longest message line (explore/real/look.tsx, `chatMeasure`): its text column at
 * 480 points wide (480 - 2 x 18 padding - 34 avatar - 10 gap). The studio resizes the chat between
 * 480 and 576 points on screen (the layouts, the divider drag); with this cap its messages wrap the
 * same at every width in that range, so it is laid out live and never re-wraps.
 */
export const CHAT_MEASURE = 400;

/** The smallest turn Skia does not treat as axis-aligned (sin > 1/4096): 0.2 pt across a window. */
const GLIDE = "0.015deg";

/**
 * A window placed by a transform instead of left/top, laid out at a whole-point size.
 *
 * - Chrome snaps a box's left/top (its border, background and shadow) to whole layout pixels, so a
 *   window gliding slowly stepped a whole point at a time while its text moved by fractions; a
 *   translate is drawn at the fractional position.
 * - Content anchored to the far edge (a chat's messages sit on the window's bottom) is placed at
 *   translate + a layout offset that Chrome snaps to whole points on its own. With a fractional
 *   height the two roundings disagree as the height sweeps: the content crept by a fraction of a
 *   point and jumped back a whole one, in single motion-blur samples (the one-frame pops in the pill
 *   to tab bar change, 14.6 s and 16.6 s). So the layout size is a whole number of points and the
 *   window is placed from its `anchor` edge: that edge, and everything hung on it, sits exactly where
 *   the rect says in every sample; the other edge moves in whole-point steps in one direction only.
 * - The shadow and the rounded clip are drawn here, by one box whose top radius follows `square`
 *   continuously; stage/Window (shared with the frozen cuts) only knows square or round.
 */
export const Win: React.FC<WinOpts> = ({ square, anchor = "top", shadow: shadowK = 1, glide, layout, fit = "crop", mask, ...props }) => {
  const pal = usePal();
  const look = useLook();
  const { rect, focused = false, opacity = 1, scale = 1, lift = 0, squareTop = false } = props;
  const w = Math.max(1, Math.round(rect.w));
  const h = Math.max(1, Math.round(rect.h));
  // The content's own layout size: the frame's size unless the scene fixes it while the
  // frame moves. Cropped by the frame, or scaled with it as a whole ("scale": by the frame's width,
  // cropped at the far edge).
  const lw = layout ? Math.max(1, layout.w) : w;
  // h 0: the frame's own height (layoutFor holds only the width).
  const lh = layout ? (layout.h > 0 ? Math.max(1, layout.h) : h) : h;
  const k0 = layout && fit === "scale" ? w / lw : 1;
  const fitted = Math.abs(k0 - 1) < 1e-6 ? 1 : k0;
  const contentTop = anchor === "bottom" && layout ? h - lh * fitted : 0;
  const y = anchor === "bottom" ? rect.y + rect.h - h : rect.y;
  const sq = clamp(square ?? (squareTop ? 1 : 0));
  const r = WINDOW_RADIUS;
  const top = r * (1 - sq);
  // RealWindow's shadow (explore/real/RealWindow.tsx), drawn by the clip box.
  const k = look?.shadow ?? 1;
  const a = (pal.dark ? 1.5 : 1) * shadowK;
  const shadow =
    lift > 0
      ? `0 0 0 0.5px rgba(0,0,0,${0.22 * a}), 0 ${16 + 14 * lift}px ${44 + 30 * lift}px rgba(0,0,0,${(0.2 + 0.06 * lift) * a * k}), 0 4px 12px rgba(0,0,0,${0.1 * a * k})`
      : focused
        ? `0 0 0 0.5px rgba(0,0,0,${0.22 * a}), 0 16px 44px rgba(0,0,0,${0.2 * a * k}), 0 4px 12px rgba(0,0,0,${0.1 * a * k})`
        : `0 0 0 0.5px rgba(0,0,0,${0.18 * a}), 0 8px 24px rgba(0,0,0,${0.12 * a * k})`;
  return (
    <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, zIndex: props.z, transform: `translate(${rect.x}px, ${y}px)` }}>
      <div style={{ position: "absolute", left: 0, top: 0, width: w, height: h, opacity, scale: String(scale * (1 + 0.012 * lift)), borderRadius: `${top}px ${top}px ${r}px ${r}px`, boxShadow: shadow, maskImage: mask, WebkitMaskImage: mask }}>
        <div style={{ position: "absolute", inset: 0, borderRadius: "inherit", overflow: "hidden", rotate: glide ?? props.kind === "sheet" ? GLIDE : undefined, background: layout ? pal.bg : undefined }}>
          {/* One wrapper whether or not the content has its own layout size, so the element tree
              is the same before, during and after a move. */}
          <div style={{ position: "absolute", left: 0, top: contentTop, width: lw, height: lh, transformOrigin: "0 0", scale: fitted === 1 ? undefined : String(fitted) }}>
            {props.kind === "chat" && look ? (
              // The chat's lines are capped at the measure they have at 480 points (CHAT_MEASURE).
              <RealLook.Provider value={{ ...look, chatMeasure: CHAT_MEASURE }}>
                <Window {...props} rect={{ x: 0, y: 0, w: lw, h: lh }} z={0} opacity={1} scale={1} lift={0} squareTop />
              </RealLook.Provider>
            ) : (
              <Window {...props} rect={{ x: 0, y: 0, w: lw, h: lh }} z={0} opacity={1} scale={1} lift={0} squareTop />
            )}
          </div>
        </div>
      </div>
    </div>
  );
};

/** A zone's highlight while something is dragged over it: enter 6 T (fade, scale 0.97 -> 1), exit 8 T. */
export const zoneLight = (t: number, on: number, off: number) => ({ opacity: span(t, on, off, 6, 8), scale: 0.97 + 0.03 * go(t, on, DUR.ENTER) });

/** A ring that runs round a window's frame when it lands in a zone: out 10 pt and gone in 20 T. */
export const SnapPulse: React.FC<{ t: number; at: number; rect: { x: number; y: number; w: number; h: number }; radius?: number }> = ({ t, at, rect, radius = 16 }) => {
  const u = t - at;
  if (u <= 0 || u >= 20) return null;
  const grow = OUT(u / 20);
  const o = go(u, 0, 2) * (1 - go(u, 4, 16));
  const d = 10 * grow;
  return <div style={{ position: "absolute", left: rect.x - d, top: rect.y - d, width: rect.w + 2 * d, height: rect.h + 2 * d, borderRadius: radius + d, boxShadow: `inset 0 0 0 ${2.5 - 1.5 * grow}px var(--ms-snap, rgba(190,214,255,0.95))`, opacity: o, zIndex: 2600, pointerEvents: "none" }} />;
};
