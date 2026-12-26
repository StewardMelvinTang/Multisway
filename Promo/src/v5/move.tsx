import React from "react";
import { clamp, press, S, spr, tween, type Rect } from "../lib/motion";
import { APPS } from "../stage/apps";
import { BrowserWin } from "./win";
import { bezier, FULL, type ViewKey } from "./camera";
import { CK } from "./card";
import { carried, pointerPath, Ptr, type ChapterItem, type HintItem, type PtrKey } from "./kit";
import { depth, Layer, type View } from "./Stage3D";
import { RU, shapeDesk } from "./shape";
import { BEAT, bar, T } from "./timeline";
import { RESIZE_T } from "./grid";
import { TOOLBAR } from "../explore/real/mac";
import { FRAME } from "./time";

// Move (film bars 29:3 to 32:4.5, the full band back after the type screen), ported from the landing-page
// cut's src/launch/move.tsx. A small window that belongs to no zone opens over the zones Shape left. With
// ⌥⌘ held it is taken from the middle of its content and carried across the zones (over the lower
// right one, then across the divider into the left zone), swaying a little with its speed, and set
// down. Then, still with ⌥⌘, two right-drags make it useful: the first pulls its upper left corner up to the
// zone's, the second its lower right corner down to the divider, and a folder that showed two photographs shows
// all six, with its sidebar beside them (folder.tsx). Files takes one of them out of it.
//
// Every contact is on an accent of the song (timeline.ts), and the last release is the push into Files. Files' scene takes over a
// moment earlier (`MOVE_END`) and draws the last of the pull itself, so that its own changes are in full swing on the push.
//
// The upper left corner goes first because of the chip: it is read while that corner is pulled, and it is gone
// before the lower right corner comes down to where it stood.
//
// The resize keeps corner and pointer together: when the right button goes down, the corner nearest the pointer is taken, and from
// then on that corner is the pointer plus the offset it had at the press, exactly, in every sample:
// no spring or ease of its own, no jump at the start. The window's content is laid out live at the
// frame's size, as an app does while it is resized.

const m = bar(29);
const b = (n: number) => m + n * BEAT;

/** Key times (film T). */
export const MK = {
  /** The window opens on 29:3 (its spring is under way on the accent), as the camera comes to rest on the MacBook (card.tsx, `CK.home`). */
  open: bar(29, 3) - 1.5,
  grab: bar(29, 4),
  /** Set down on the hit out of the drop-out. */
  drop: bar(30, 4),
  /** The first pull, from the upper left corner (the band is a hair early on this beat, and so is the press). */
  r1: bar(31, 2) - 0.6,
  r1up: bar(31, 4),
  /** The second, from the lower right corner: taken on the 808 of bar 32, let go on the push out of it. */
  r2: bar(32, 2),
  r2up: T.files,
};
/** The scene ends 5 T before its last release (the push into bar 33), while the hand is still arriving: Files goes on with the same window and hand. */
export const MOVE_END = T.files - 5;

/** Where the window opens: small, over the divider, belonging to no zone. */
const A: Rect = { x: 575, y: 205, w: 360, h: 250 };
/** The pointer's grip for the move: the middle of the content. */
const GRIP = { x: A.x + 190, y: A.y + 150 };
/** Where it is set down (the grip's last point): the window then spans 130..490 x 330..580, in the left zone. */
const SET = { x: 320, y: 480 };
const D: Rect = { ...A, x: A.x + SET.x - GRIP.x, y: A.y + SET.y - GRIP.y };

/** Resize 1: pressed inside, near the upper left corner, which is pulled to 12 pt from the zone's edges. */
const P1 = { x: D.x + 92, y: D.y + 76 };
const PULL1 = { x: 12 - D.x, y: 66 - D.y };
const R1: Rect = { x: D.x + PULL1.x, y: D.y + PULL1.y, w: D.w - PULL1.x, h: D.h - PULL1.y };
/**
 * Resize 2: pressed inside, near the lower right corner, which is pulled to 12 pt from the divider and down to the
 * last points the camera sees well (`RESIZE`): the held corner stays in the picture.
 */
const P2 = { x: R1.x + R1.w - 112, y: R1.y + R1.h - 100 };
const PULL2 = { x: 628 - (R1.x + R1.w), y: 810 - (R1.y + R1.h) };
/** The window as Move leaves it (for Files, Touch and Displays). */
export const MOVE_END_RECT: Rect = { ...R1, w: R1.w + PULL2.x, h: R1.h + PULL2.y };

/**
 * The pointer. The carry is one flowing stroke: down and right over the lower right zone, then a
 * long sweep left across the divider, easing into the set-down. Each resize is one stroke of its own (`pulled`).
 */
const PTR: PtrKey[] = [
  // The pointer comes in from just right of the window as it opens.
  [b(1.8), 1000, 520, true],
  [MK.grab - 3, GRIP.x + 3, GRIP.y + 4, true],
  [MK.grab, GRIP.x, GRIP.y, true],
  [b(4.4), GRIP.x + 235, GRIP.y + 185],
  [b(5.7), 575, 455],
  [MK.drop - 1.5, SET.x, SET.y, true],
  [MK.drop + 2, SET.x, SET.y, true],
  [MK.r1 - 4, P1.x + 2, P1.y + 3, true],
  [MK.r1, P1.x, P1.y, true],
  [MK.r1up, P1.x + PULL1.x, P1.y + PULL1.y, true],
  [MK.r1up + 2, P1.x + PULL1.x, P1.y + PULL1.y, true],
  [MK.r2 - 4, P2.x - 3, P2.y - 2, true],
  [MK.r2, P2.x, P2.y, true],
  [MK.r2up, P2.x + PULL2.x, P2.y + PULL2.y, true],
];
/** The shared pointer (kit.tsx, `pointerPath`). */
const P = pointerPath(PTR, [[MK.grab, MK.drop], [MK.r1, MK.r1up], [MK.r2, MK.r2up]]);
/**
 * A pull: the size changes at once, half the way is done before half the time, and the hand slows into the corner's place only
 * just before it lets go there: it never waits. One direction leads a little, so the stroke is a hand's and not a ruler's:
 * upwards in the first pull; sideways in the second (`ACROSS`), in which the folder's sidebar is half way in on the accent 32:3.
 * Downwards the second pull is still under way as the hand lets go (`FIRM`): it stops hard, on the push.
 */
const PULL = bezier(0.3, 0, 0.55, 1);
const ACROSS = bezier(0.25, 0, 0.4, 1);
const FIRM = bezier(0.3, 0, 0.6, 0.88);
const up = (u: number) => PULL(clamp(u * 1.04));
function pulled(t: number, from: number, to: number, p: { x: number; y: number }, by: { x: number; y: number }, ex: (u: number) => number, ey: (u: number) => number) {
  const u = clamp((t - from) / (to - from));
  return { x: p.x + by.x * ex(u), y: p.y + by.y * ey(u) };
}
/** Where the pointer is. It lets go of the window on the push (`MK.r2up`) and rests there: Files takes it on from this point. */
export const movePointer = (t: number) =>
  t > MK.r1 && t < MK.r1up ? pulled(t, MK.r1, MK.r1up, P1, PULL1, PULL, up) : t > MK.r2 && t < MK.r2up ? pulled(t, MK.r2, MK.r2up, P2, PULL2, ACROSS, FIRM) : P.at(t);

/**
 * The window's frame at time t: carried 1:1 with the pointer from the grab to the set-down; then each
 * resize moves its corner by exactly the pointer's travel since the press.
 */
export function moveRect(t: number): Rect {
  const p = movePointer(t);
  if (t < MK.grab) return A;
  if (t < MK.drop) return { ...A, x: A.x + p.x - GRIP.x, y: A.y + p.y - GRIP.y };
  if (t < MK.r1) return D;
  if (t < MK.r1up) {
    // The right and bottom edges stay exactly still: the size is a whole number of points (as Win
    // draws it) measured back from them, so the held corner is within half a point of the pointer's
    // offset and the fixed edges never shimmer.
    const w = Math.round(D.w - (p.x - P1.x)), h = Math.round(D.h - (p.y - P1.y));
    return { x: D.x + D.w - w, y: D.y + D.h - h, w, h };
  }
  if (t < MK.r2) return R1;
  if (t < MK.r2up) return { ...R1, w: R1.w + p.x - P2.x, h: R1.h + p.y - P2.y };
  return MOVE_END_RECT;
}

/** The corner the pointer holds during a resize (for measuring): its offset from the pointer is constant. */
export function heldCorner(t: number): { x: number; y: number } | null {
  const r = moveRect(t);
  if (t >= MK.r1 && t < MK.r1up) return { x: r.x, y: r.y };
  if (t >= MK.r2 && t < MK.r2up) return { x: r.x + r.w, y: r.y + r.h };
  return null;
}

/**
 * The keys go down with the first chip and stay down until the mouse lets go; then again for the resize, whose chip
 * stays for the first pull and the start of the second, and leaves as the window comes down to its place.
 */
export const MOVE_HINTS: HintItem[] = [
  { at: b(2.2), out: MK.drop + 1, keys: ["⌥", "⌘"], label: "Hold, then drag anywhere to move", shadow: 0.5, holds: [[b(2.2) + 3, MK.drop + 2]] },
  { at: bar(30, 4.5) + 4, out: MK.r2 + 8, keys: ["⌥", "⌘"], label: "Right-drag to resize", shadow: 0.5, holds: [[MK.r1 - 5, MK.r2up + 2]] },
];

/** Taken over from the grid headline (grid.ts). */
export const MOVE_CAPTION: ChapterItem[] = [{ at: RESIZE_T.docked - 60, from: RESIZE_T.docked, out: MOVE_END - 2, word: "Move", rest: "and resize from anywhere" }];

/**
 * Camera: it turns with the carry, closer and tilted, and arrives as the window is set down; then on to the left zone, where it
 * is a moment before the first pull and stands still until the last release. (`sy`: the lid stays 22 px under the caption's letters.)
 */
const CARRY: Partial<View> = { x: 700, y: 450, zoom: 0.95, rx: 4, ry: 5.5, sx: 960, sy: 634 };
const RESIZE: Partial<View> = { x: 630, y: 450, zoom: 0.94, rx: 2.5, ry: 5.5, sx: 960, sy: 630 };
export const MOVE_VIEW: ViewKey[] = [
  // No key before `CK.home` (card.tsx): until then the headline's camera brings the MacBook back.
  [CK.home + 0.1, FULL],
  [MK.drop, CARRY],
  [MK.r1 - 4, RESIZE],
  [MK.r2up - 0.5, RESIZE],
];
/** The camera's drift for Move (chapters.ts `life`; Files takes it on, so it comes back slowly there): none while the window is resized. */
export const moveLife = (t: number) => 1 - Math.min(tween(t, MK.drop, MK.r1 - 4), 1 - tween(t, MK.r2up, MK.r2up + 30));

export const moveApp = (t: number, loop?: MoveLoop) => (t < MK.open + 4 || (loop && t >= loop.close + SHUT_FOR) ? APPS.sheet.app : "Finder");

/** Where the mouse is from the pointer's tip while it carries (its centre, points at size 1): just left of it, below. */
const MOUSE_CARRY = { x: -17, y: 22 };
/**
 * While a corner is pulled the mouse keeps one place from that corner, the same in both resizes: this far
 * inside the window from it (its centre, desk points), clear of the arrow.
 */
const MOUSE_IN = { x: 154, y: 94 };
const MOUSE_R1 = { x: MOUSE_IN.x - (P1.x - D.x), y: MOUSE_IN.y - (P1.y - D.y) };
export const MOUSE_R2 = { x: -MOUSE_IN.x - (P2.x - R1.x - R1.w), y: -MOUSE_IN.y - (P2.y - R1.y - R1.h) };

/** A small mouse beside the pointer with the held button lit (the old one, in the light appearance). `x`, `y`: its centre. */
export const Mouse: React.FC<{ x: number; y: number; side: "left" | "right"; opacity: number; size: number }> = ({ x, y, side, opacity, size }) =>
  opacity <= 0.01 ? null : (
    // It travels with the pointer and never covers a corner being pulled. Its button
    // stays lit until the button is let go.
    <div style={{ position: "absolute", left: x - 13 * size, top: y - 16 * size, opacity, scale: String(size), transformOrigin: "0 0" }}>
      <svg width="26" height="32" viewBox="0 0 26 32" style={{ display: "block", filter: "drop-shadow(0 1.5px 3px rgba(0,0,0,0.22))" }}>
        <rect x="1.5" y="1.5" width="23" height="29" rx="11.5" fill="#FFFFFF" stroke="rgba(0,0,0,0.38)" strokeWidth="1.3" />
        <path d={side === "left" ? "M13 2.2 V13.5 H2.2 V13 A10.8 10.8 0 0 1 13 2.2 Z" : "M13 2.2 V13.5 H23.8 V13 A10.8 10.8 0 0 0 13 2.2 Z"} fill="var(--ms-accent, #0088FF)" />
        <path d="M13 2 V13.5 M2 13.5 H24" stroke="rgba(0,0,0,0.38)" strokeWidth="1.1" />
      </svg>
    </div>
  );

/**
 * The sway: while carried, the window leans with its speed (up to 3 degrees), a little late, as a thing with weight does. Once it
 * is set down it swings past upright and back (`SWING` degrees). It turns about the grip, so the point under the pointer never moves.
 */
const sway = carried(movePointer, MK.grab, MK.drop, { w: 0.6, z: 0.42, tilt: 0.11, maxTilt: 3 });
const SWING = 1.2;
const leaning = (t: number) => sway(t).tilt + SWING * kick(t, MK.drop, { w: 13, z: 0.4 });

/** A push at `at` and what a spring makes of it: out at once (1 at its farthest), back, a little past rest. */
export function kick(t: number, at: number, { w, z }: { w: number; z: number }): number {
  const s = (t - at) / 30;
  if (s <= 0) return 0;
  const k = Math.sqrt(1 - z * z);
  return (Math.exp(-z * w * s) * Math.sin(w * k * s)) / (Math.exp((-z * Math.acos(z)) / k) * k);
}
/**
 * What a release does to the window: the pulled corner gives a point or two outwards and comes back once, the opposite corner stays where
 * it is. (Small, and once only: there are two of them close together.) To be spread over `BrowserWin` with its `rect`.
 */
export function settling(t: number, r: Rect): { rect: Rect; scale: number; carry: number } {
  const first = 0.0045 * kick(t, MK.r1up, { w: 15, z: 0.85 }), second = 0.004 * kick(t, MK.r2up, { w: 24, z: 0.85 });
  const by = first + second, side = t < MK.r2 ? -1 : 1;
  // While a corner is held the window is off the screen by a little: its shadow says so, its size does not (`BrowserWin` grows by 0.8 % with `carry`).
  const lifted = (from: number, to: number) => (t < to ? spr(t, from, { w: 16, z: 1 }) : 1 - spr(t, to, { w: 13, z: 1 }));
  const carry = 0.45 * Math.max(lifted(MK.r1, MK.r1up), lifted(MK.r2, MK.r2up));
  return { rect: { ...r, x: r.x + (side * r.w * by) / 2, y: r.y + (side * r.h * by) / 2 }, scale: (1 + by) / (1 + 0.008 * carry), carry };
}

/**
 * While a resize runs, the content is laid out at the frame's width at the output frame's own time
 * (film T on the 1/60 s grid), the same in every motion-blur sample of that frame: it is laid
 * out between frames, never inside one, so no frame blends two layouts. The frame's edge itself still
 * moves within the shutter (by two or three points at its fastest).
 */
export function frameLayout(t: number): { w: number; h: number } | undefined {
  const resizing = (t >= MK.r1 && t < MK.r1up) || (t >= MK.r2 && t < MK.r2up);
  if (!resizing) return undefined;
  const q = Math.round(t / FRAME) * FRAME;
  const w = moveRect(Math.max(q, t >= MK.r2 ? MK.r2 : MK.r1)).w;
  // (In the second pull by fractions of a point: at its slow end the photographs would move in steps of a whole one.)
  return { w: t >= MK.r2 ? w : Math.round(w), h: 0 };
}
/**
 * The part of the terminal that is dark (under its tab strip and title bar), where the free window's shadow is
 * fainter: it read as a black halo there. Its corner is the zone's, to a point.
 */
export const TERMINAL_BODY: Rect = { x: RU.x, y: RU.y + 60, w: RU.w, h: RU.h - 60 };
/** How strong the shadow is over it. */
export const DARK_K = 0.3;

/**
 * The landing page's clip (clips.tsx) does not go on to Files: `at` is the pointer from `from` on (T), on its way to the folder's red button, and a
 * click there (`close`) closes the window, as Stack closes its free one. So the picture is the one the chapter starts with.
 */
export type MoveLoop = { from: number; close: number; gone: number; at: (t: number) => { x: number; y: number }; press: (t: number) => number };
/** The folder's red button. */
export const MOVE_RED = { x: MOVE_END_RECT.x + 26, y: MOVE_END_RECT.y + TOOLBAR / 2 };
/** How long a window takes to close (T; six frames): it draws together, whole and solid, and is gone. */
const SHUT_FOR = 3;

/** Move's scene, in the screen's plane: Shape's desktop as it was left, the window, the pointer. */
export const moveUnder = (t: number, zoom: number, loop?: MoveLoop) => {
  const p = loop && t >= loop.from ? loop.at(t) : movePointer(t);
  const shut = loop ? tween(t, loop.close, loop.close + SHUT_FOR, (x) => x ** 1.6) : 0;
  const closed = shut >= 1;
  const signs = loop ? tween(t, loop.close - 8, loop.close - 5) * (1 - clamp(6 * shut)) : 0;
  const open = spr(t, MK.open, S.ui);
  const sized = settling(t, moveRect(t));
  const rect: Rect = { ...sized.rect, y: sized.rect.y + (1 - clamp(open)) * 30 };
  const carrying = press(t, MK.grab, MK.drop);
  const sizing = Math.max(press(t, MK.r1, MK.r1up), press(t, MK.r2, MK.r2up));
  const shown = tween(t, b(1.8), b(1.8) + 8) * (loop ? 1 - tween(t, loop.gone, loop.gone + 12) : 1);
  const size = clamp(1.5 / Math.sqrt(zoom), 1, 1.7);
  // The shadow drops as the window is picked up and comes back up, a little slower, when it is set down.
  const held = t < MK.drop ? spr(t, MK.grab, { w: 13, z: 1 }) : 1 - spr(t, MK.drop, { w: 9, z: 1 });
  const g = t < MK.drop ? p : SET;
  const at = t < (MK.r1up + MK.r2) / 2 ? MOUSE_R1 : MOUSE_R2;
  return (
    <>
      {shapeDesk(t, { sheetFocused: t < MK.open + 4 || closed })}
      {t >= MK.open - 1 && !closed && (
        <Layer z={depth(8, 0)}>
          <BrowserWin
            rect={rect}
            z={30}
            focused={t >= MK.open + 4}
            opacity={clamp(open * 2)}
            scale={(0.9 + 0.1 * clamp(open, 0, 1.06)) * sized.scale * (1 - 0.16 * shut)}
            shade={1 - shut}
            carry={Math.max(held, sized.carry)}
            turn={{ ...g, deg: leaning(t) }}
            dark={{ rect: TERMINAL_BODY, k: DARK_K }}
            layout={frameLayout(t)}
          />
          {signs > 0.01 && <Signs {...MOVE_RED} shown={signs} pressed={clamp(loop!.press(t))} />}
        </Layer>
      )}
      {shown > 0.001 && (
        <Layer z={9}>
          <Mouse x={p.x + MOUSE_CARRY.x * size} y={p.y + MOUSE_CARRY.y * size} side="left" opacity={carrying * shown} size={size} />
          <Mouse x={p.x + at.x} y={p.y + at.y} side="right" opacity={sizing * shown} size={size} />
        </Layer>
      )}
      <Ptr x={p.x} y={p.y} zoom={zoom} opacity={shown} clicks={loop ? [loop.close] : undefined} pressed={loop && t >= loop.from ? loop.press(t) : P.press(t)} />
    </>
  );
};

/** The signs on a window's three buttons, there while the pointer is on them; the red one darkens as it is pressed. `x`, `y`: the red one's centre. */
const Signs: React.FC<{ x: number; y: number; shown: number; pressed: number }> = ({ x, y, shown, pressed }) => (
  <svg width={64} height={14} viewBox="0 0 64 14" style={{ position: "absolute", left: x - 7, top: y - 7, zIndex: 40, overflow: "visible", opacity: shown }}>
    <circle cx={7} cy={7} r={7} fill="#000" opacity={0.22 * pressed} />
    <path d="M4.5 4.5L9.5 9.5M9.5 4.5L4.5 9.5M27 7H33M53 4V10M50 7H56" fill="none" stroke="rgba(0,0,0,0.6)" strokeWidth={1.5} strokeLinecap="round" />
  </svg>
);

export const MoveOver: React.FC<{ t: number; zoom: number }> = () => null;
