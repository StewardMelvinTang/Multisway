import React from "react";
import { C } from "../theme";
import { clamp, glide2, press, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { Window } from "../stage/Window";
import { tabBarTabCenter } from "../stage/StackBars";
import { Ghost } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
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

// ---------------------------------------------------------------- the landing page's version

/**
 * The landing page's Move clip tells the story from the start: the Browser window leaves the left
 * stack by its tab, is freed on the line between the zones (README, "Drag a tab to another zone",
 * "Out of every zone"), and is then moved and resized from its middle with ⌥⌘. Only the page's loop
 * (page.tsx) turns this on; the launch cut keeps MoveScene.
 */
export const PageMove = React.createContext(false);

/** The left stack after the Browser tab has left it. */
export const LEFT3: Kind[] = ["pdf", "code", "chat"];
const LEFT_ZONE: Rect = { x: 0, y: 24, w: 640, h: 876 };
const LINE = 640;
const browserTab = tabBarTabCenter(LEFT_ZONE, 4, 1);

export const PK = { press: m + 30, lift: m + 36, drop: m + 66, grab: m + 86, put: m + 108, rgrab: m + 118, rdrop: m + 140 };
/** Where the tab is let go: on the line between the left zone and the right ones. */
const DROP = { x: LINE + 10, y: 380 };
/** The freed window: its size before it was snapped, centred where it was let go. */
const B: Rect = { x: DROP.x - 240, y: DROP.y - 150, w: 480, h: 340 };
const GRIP2 = { x: B.x + 240, y: B.y + 185 };
const MOVE2 = { x: 170, y: 40 };
const GROW2 = { x: 110, y: 90 };

const PAGE_PTR: K2[] = [
  [m + 6, 1100, 760],
  [m + 26, browserTab.x + 4, browserTab.y + 6, true],
  [m + 36, browserTab.x + 4, browserTab.y + 6, true],
  [m + 50, 470, 250],
  [m + 62, DROP.x, DROP.y, true],
  [m + 68, DROP.x, DROP.y, true],
  [m + 82, GRIP2.x, GRIP2.y, true],
  [m + 88, GRIP2.x, GRIP2.y, true],
  [m + 106, GRIP2.x + MOVE2.x, GRIP2.y + MOVE2.y, true],
  [m + 120, GRIP2.x + MOVE2.x, GRIP2.y + MOVE2.y, true],
  [m + 138, GRIP2.x + MOVE2.x + GROW2.x, GRIP2.y + MOVE2.y + GROW2.y, true],
  [m + 146, GRIP2.x + MOVE2.x + GROW2.x, GRIP2.y + MOVE2.y + GROW2.y, true],
  [m + 164, 1150, 790],
];
const pagePtr = (t: number) => glide2(t, PAGE_PTR);

export const PAGE_MOVE_HINTS: HintItem[] = [
  { at: m + 10, out: m + 64, label: "Drag a tab out to free its window." },
  { at: m + 74, out: m + 110, keys: ["⌥", "⌘"], label: "Hold, then drag anywhere to move.", presses: [PK.grab] },
  { at: m + 116, out: m + 148, keys: ["⌥", "⌘"], label: "Right-drag to resize.", presses: [PK.rgrab] },
];

/** How far the dragged tab is into the band either side of the line, 0 to 1 (40 pt wide). */
const freeAt = (t: number) => {
  if (t < PK.lift || t >= PK.drop + 6) return 0;
  const near = 1 - clamp((Math.abs(pagePtr(t).x - LINE) - 30) / 40);
  return t < PK.drop ? near : 1 - tween(t, PK.drop, PK.drop + 6);
};

/** The dashed outline a tab shows where letting go would free its window. */
const FreeOutline: React.FC<{ x: number; y: number; opacity: number }> = ({ x, y, opacity }) =>
  opacity <= 0.01 ? null : (
    <div style={{ position: "absolute", left: x - 130, top: y - 92, width: 260, height: 184, opacity, zIndex: 2890, borderRadius: 12, border: "2px dashed rgba(244,247,251,0.85)", background: "rgba(106,155,242,0.14)", scale: String(0.92 + 0.08 * opacity) }}>
      <div style={{ position: "absolute", left: "50%", bottom: 10, translate: "-50% 0", padding: "3px 9px", borderRadius: 999, background: "rgba(20,28,46,0.85)", color: "#F4F7FB", fontSize: 11, fontWeight: 600, whiteSpace: "nowrap" }}>Free window</div>
    </div>
  );

/** The page's Move scene: tab out, freed, moved, resized. */
export const PageMoveScene: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  if (t < m) return null;
  const p = pagePtr(t);
  const free = freeAt(t);
  const lift = t >= PK.lift && t < PK.drop ? spr(t, PK.lift, S.ui) : 0;
  const ghost = t >= PK.lift && t < PK.drop + 8;
  const open = t >= PK.drop ? spr(t, PK.drop, S.ui) : 0;
  const at = { x: GRIP2.x + MOVE2.x, y: GRIP2.y + MOVE2.y };
  const moved = t < PK.grab ? { x: 0, y: 0 } : t < PK.put ? { x: p.x - GRIP2.x, y: p.y - GRIP2.y } : MOVE2;
  const grown = t < PK.rgrab ? { x: 0, y: 0 } : t < PK.rdrop ? { x: p.x - at.x, y: p.y - at.y } : GROW2;
  const rect: Rect = { x: B.x + moved.x, y: B.y + moved.y, w: B.w + grown.x, h: B.h + grown.y };
  const carried = press(t, PK.grab, PK.put);
  const sizing = press(t, PK.rgrab, PK.rdrop);
  const shown = Math.min(tween(t, m + 6, m + 16), 1 - tween(t, m + 152, m + 164));
  const size = clamp(1.5 / Math.sqrt(zoom), 1, 1.7);
  return (
    <>
      {t >= PK.drop && (
        <Layer z={depth(8, 0) + 3 * carried}>
          <Window kind={KIND} rect={rect} z={30} focused opacity={clamp(open * 2)} scale={0.9 + 0.1 * clamp(open, 0, 1.06)} lift={0.5 * carried} />
        </Layer>
      )}
      {free > 0.01 && (
        <Layer z={depth(6, 0)}>
          {/* The line between the zones lights up along its whole length. */}
          <div style={{ position: "absolute", left: LINE - 2, top: 24, width: 4, height: 876, zIndex: 2401, opacity: free, borderRadius: 2, background: "#8DB6FA", boxShadow: "0 0 14px 3px rgba(106,155,242,0.85)" }} />
        </Layer>
      )}
      {ghost && (
        <Layer z={depth(7, 0) + 20 * lift}>
          <FreeOutline x={p.x} y={p.y} opacity={free} />
          <Ghost x={p.x} y={p.y} kind={KIND} lift={(lift || 1) * (1 - 0.45 * free)} titleOpacity={1 - free} opacity={t < PK.drop ? clamp(lift * 2) : 1 - tween(t, PK.drop, PK.drop + 7)} />
        </Layer>
      )}
      {shown > 0.001 && (
        <Layer z={9}>
          <Mouse x={p.x} y={p.y} side="left" opacity={carried * shown} size={size} />
          <Mouse x={p.x} y={p.y} side="right" opacity={sizing * shown} size={size} />
        </Layer>
      )}
      <Ptr x={p.x} y={p.y} zoom={zoom} opacity={shown} pressed={Math.max(press(t, PK.press, PK.drop), carried, sizing)} />
    </>
  );
};

/** The pointer path, for the style exploration's cameras (src/explore/film/focus.ts). */
export const movePointer = ptr;
