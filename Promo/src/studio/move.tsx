import React from "react";
import { C } from "../theme";
import { type Rect } from "../lib/motion";
import { depth, Layer, layoutFor, openedAt, pressOf, Ptr, ptrPath, ptrScale, shownFrom, span, type HintItem, type PathKey, Win } from "./kit";
import { windowOpen } from "./open";
import { T } from "./timeline";

// 0:39–0:44 — Move (bars 23–25), forked from src/launch/move.tsx. A window that belongs to no zone
// opens over the three zones. With ⌥⌘ held it is dragged from the middle of its content; then, with
// the pointer still in the middle, a right-drag resizes it from its lower right corner. It stays
// where it is left for the rest of the film, inside the left zone.

const m = T.move;
/** Key times of the chapter (T). */
export const MK = { open: m - 7.5, grab: m + 45, drop: m + 75, rgrab: m + 105, rdrop: m + 135 };
/**
 * The chapter's opening beat, centred on its apex (T.move, the camera's breath): the free window
 * opens from the Dock (MK.open, half a beat before the apex; open.tsx `windowOpen`, 12 T) and its
 * page settles, so the chapter starts with the window it is about.
 */
export const INTRO = { from: m - 13.5, to: m + 13.5 };

const KIND = "browser";
/** Where the window opens. */
const A: Rect = { x: 560, y: 170, w: 400, h: 300 };
/**
 * How far it is carried, and how far its lower right corner is then pulled: it ends at 30..470 x
 * 290..690, inside the left zone (shape.tsx SEAM1 = 480), clear of the right stacks' pills.
 */
const MOVE = { x: -530, y: 120 };
const GROW = { x: 40, y: 100 };
/** The pointer's grip: the middle of the content, for the move and for the resize. */
const GRIP = { x: A.x + 200, y: A.y + 165 };

// It reaches the window 1.5 T before ⌥⌘ and the button go down, carries it, rests, then pulls the
// corner with the right button (kit.tsx, `ptrPath`).
const PTR: PathKey[] = [
  [m + 18, 1180, 700],
  [m + 43.5, GRIP.x, GRIP.y, true],
  [m + 47, GRIP.x, GRIP.y, true],
  [m + 71, GRIP.x + MOVE.x, GRIP.y + MOVE.y, true],
  [m + 107, GRIP.x + MOVE.x, GRIP.y + MOVE.y, true],
  [m + 131, GRIP.x + MOVE.x + GROW.x, GRIP.y + MOVE.y + GROW.y, true],
  [m + 139, GRIP.x + MOVE.x + GROW.x, GRIP.y + MOVE.y + GROW.y, true],
  [m + 166, 1090, 770, true],
];
const ptr = ptrPath(PTR);
export const movePointer = ptr;

export const MOVE_APP = "Browser";
/** The window takes the focus (and the menu bar) as it opens. */
const FOCUS_AT = openedAt(MK.open);
/** When the Move window takes the focus and the menu bar (the frame it is first shown), for Studio.tsx's `appAt`. */
export const MOVE_FOCUS_AT = FOCUS_AT;
/** The corner pull's run (PTR: m + 107 to m + 131). */
const RESIZE = { t0: m + 107, dur: 24 };

export const MOVE_HINTS: HintItem[] = [
  { at: m + 22, out: m + 86, keys: ["⌥", "⌘"], label: "Hold, then drag anywhere to move.", presses: [MK.grab] },
  { at: m + 94, out: m + 158, keys: ["⌥", "⌘"], label: "Right-drag to resize.", presses: [MK.rgrab] },
];

/** A small mouse beside the pointer, with the button that is held lit. */
const Mouse: React.FC<{ x: number; y: number; side: "left" | "right"; opacity: number; size: number }> = ({ x, y, side, opacity, size }) =>
  opacity <= 0.01 ? null : (
    <div style={{ position: "absolute", left: x + 26 * size, top: y + 30 * size, opacity, scale: String(size), transformOrigin: "0 0", zIndex: 3001 }}>
      <svg width="26" height="32" viewBox="0 0 26 32" style={{ display: "block", filter: "drop-shadow(0 2px 4px rgba(0,0,0,0.5))" }}>
        <rect x="1.5" y="1.5" width="23" height="29" rx="11.5" fill="rgba(22,30,46,0.94)" stroke="rgba(244,247,251,0.85)" strokeWidth="1.6" />
        <path d={side === "left" ? "M13 2.3 V13.5 H2.3 V13 A10.7 10.7 0 0 1 13 2.3 Z" : "M13 2.3 V13.5 H23.7 V13 A10.7 10.7 0 0 0 13 2.3 Z"} fill={C.blue400} />
        <path d="M13 2 V13.5 M2 13.5 H24" stroke="rgba(244,247,251,0.85)" strokeWidth="1.4" />
      </svg>
    </div>
  );

/** The window of the Move section and its pointer, over the MacBook's zones (a plain function). */
export function moveScene(t: number, zoom: number, focusUntil: number): React.ReactElement[] {
  if (t < MK.open - 1) return [];
  const p = ptr(t);
  const at = { x: GRIP.x + MOVE.x, y: GRIP.y + MOVE.y };
  const moved = t < MK.grab ? { x: 0, y: 0 } : t < MK.drop ? { x: p.x - GRIP.x, y: p.y - GRIP.y } : MOVE;
  const grown = t < MK.rgrab ? { x: 0, y: 0 } : t < MK.rdrop ? { x: p.x - at.x, y: p.y - at.y } : GROW;
  const rect: Rect = { x: A.x + moved.x, y: A.y + moved.y, w: A.w + grown.x, h: A.h + grown.y };
  // It opens from the Dock (open.tsx, `windowOpen`: the film's one window-open animation).
  const open = windowOpen(t, MK.open, rect);
  // The corner pull is laid out once, at the size it is pulled to, and uncovered by the moving
  // corner (kit.tsx, `layoutFor`): the page does not re-flow while the corner moves.
  const sizing0 = { w: A.w, h: A.h };
  const layout = layoutFor(t, RESIZE.t0, RESIZE.dur, sizing0, { w: A.w + GROW.x, h: A.h + GROW.y });
  const carried = pressOf(t, MK.grab, MK.drop);
  const sizing = pressOf(t, MK.rgrab, MK.rdrop);
  const shown = span(t, m + 18, m + 158, 8, 10);
  const size = ptrScale(zoom);
  return [
    <Layer key="move-win" z={depth(8)}>
      <Win kind={KIND} rect={open.rect} z={30} focused={t >= FOCUS_AT && t < focusUntil} opacity={shownFrom(t, MK.open)} scale={open.scale} lift={0.5 * carried} layout={layout} />
    </Layer>,
    <Layer key="move-mouse" z={9}>
      {shown > 0.001 && (
        <>
          <Mouse x={p.x} y={p.y} side="left" opacity={carried * shown} size={size} />
          <Mouse x={p.x} y={p.y} side="right" opacity={sizing * shown} size={size} />
        </>
      )}
    </Layer>,
    <Ptr key="move-ptr" x={p.x} y={p.y} zoom={zoom} opacity={shown} pressed={Math.max(carried, sizing)} />,
  ];
}
