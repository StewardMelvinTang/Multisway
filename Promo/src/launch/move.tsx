import React from "react";
import { C } from "../theme";
import { clamp, glide2, press, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { Window } from "../stage/Window";
import { depth, Layer } from "./space";
import { Ptr, type HintItem } from "./kit";
import { T } from "./timeline";

// 0:44–0:50 — Move (bars 23–25). A window that belongs to no zone opens over the three zones. With
// ⌥⌘ held it is dragged from the middle of its content; then, with the pointer still in the middle,
// a right-drag resizes it from its lower right corner (README, "Move or resize a window from its
// content area"; both gestures are turned on in Settings). It stays where it is left for the rest of
// the film, inside the left zone.

const m = T.move;
export const MK = { open: m + 10, grab: m + 45, drop: m + 75, rgrab: m + 105, rdrop: m + 135 };

const KIND = "browser";
/** Where the window opens. */
const A: Rect = { x: 520, y: 170, w: 480, h: 340 };
/** How far it is carried, and how far its lower right corner is then pulled. */
const MOVE = { x: -480, y: 110 };
const GROW = { x: 110, y: 90 };
/** The pointer's grip: the middle of the content, for the move and for the resize. */
const GRIP = { x: A.x + 240, y: A.y + 185 };

const PTR: K2[] = [
  [m + 18, 1180, 700],
  [m + 38, GRIP.x, GRIP.y, true],
  [m + 47, GRIP.x, GRIP.y, true],
  [m + 71, GRIP.x + MOVE.x, GRIP.y + MOVE.y, true],
  [m + 107, GRIP.x + MOVE.x, GRIP.y + MOVE.y, true],
  [m + 131, GRIP.x + MOVE.x + GROW.x, GRIP.y + MOVE.y + GROW.y, true],
  [m + 142, GRIP.x + MOVE.x + GROW.x, GRIP.y + MOVE.y + GROW.y, true],
  [m + 166, 1090, 770],
];
const ptr = (t: number) => glide2(t, PTR);

export const MOVE_APP = "Browser";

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

/** The window of the Move section and its pointer, drawn over the first display's zones. */
export const MoveScene: React.FC<{ t: number; zoom: number; focusUntil: number }> = ({ t, zoom, focusUntil }) => {
  if (t < MK.open - 1) return null;
  const p = ptr(t);
  const open = spr(t, MK.open, S.ui);
  const at = { x: GRIP.x + MOVE.x, y: GRIP.y + MOVE.y };
  const moved = t < MK.grab ? { x: 0, y: 0 } : t < MK.drop ? { x: p.x - GRIP.x, y: p.y - GRIP.y } : MOVE;
  const grown = t < MK.rgrab ? { x: 0, y: 0 } : t < MK.rdrop ? { x: p.x - at.x, y: p.y - at.y } : GROW;
  const rect: Rect = { x: A.x + moved.x, y: A.y + moved.y + (1 - clamp(open)) * 30, w: A.w + grown.x, h: A.h + grown.y };
  const carried = press(t, MK.grab, MK.drop);
  const sizing = press(t, MK.rgrab, MK.rdrop);
  const shown = Math.min(tween(t, m + 18, m + 28), 1 - tween(t, m + 156, m + 168));
  const size = clamp(1.5 / Math.sqrt(zoom), 1, 1.7);
  return (
    <>
      <Layer z={depth(8, 0) + 3 * carried}>
        <Window kind={KIND} rect={rect} z={30} focused={t < focusUntil} opacity={clamp(open * 2)} scale={0.9 + 0.1 * clamp(open, 0, 1.06)} lift={0.5 * carried} />
      </Layer>
      {shown > 0.001 && (
        <Layer z={9}>
          <Mouse x={p.x} y={p.y} side="left" opacity={carried * shown} size={size} />
          <Mouse x={p.x} y={p.y} side="right" opacity={sizing * shown} size={size} />
        </Layer>
      )}
      <Ptr x={p.x} y={p.y} zoom={zoom} opacity={shown} pressed={Math.max(carried, sizing)} />
    </>
  );
};
