import React from "react";
import { C, FONT, UI } from "../theme";
import { clamp, mixRect, type Rect } from "../lib/motion";
import { stackFrame, zones } from "../lib/layout";
import { tabBarTabCenter } from "../stage/StackBars";
import { barTabs, StackBar } from "./bars";
import { Divider, ZoneHighlight } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { cutAt, depth, openedAt, DUR, enterOf, go, Layer, pressOf, Ptr, ptrPath, Slot, SnapPulse, span, type HintItem, type PathKey, Win } from "./kit";
import { STUDIO_UI } from "./Stage";
import { DESK } from "./desk";
import { LEFT2, RIGHT2 } from "./stack";
import { MK, moveScene } from "./move";
import { T } from "./timeline";

// 0:28–0:39 — Shape (bars 17–22), and the Studio Display's desk (bars 26–27). Forked from
// src/launch/shape.tsx. The layout changes four times, a bar each: the zones light up, the two stacks
// follow their zones and windows from the right stack snap into the new ones. Then a drag on the
// line between two windows resizes both, and Split Below from a tab's menu makes a third zone.

const h = T.shape;
const d = T.displays;
const SEAM0 = DESK.w * 0.4;
/**
 * Where the drag leaves the seam: the chat narrows from 576 to 480 points (and the sheet widens), so
 * the chat stays under the 600 at which its sidebar appears.
 */
export const SEAM1 = 480;


// ---------------------------------------------------------------- layouts with windows
//
// Five layout changes in 4 s, each flashing the wallpaper and a blue tint, left nothing on screen to
// say why. So there are three changes, one every three beats, each answering a
// visible choice in the menu bar item's Layout menu (docs: "Choose a layout in the menu bar item's
// Layout menu. Each item shows a small diagram of its zones"): the pointer opens the menu, goes to
// Layout, takes an item; the menu closes and the windows travel straight from their old frames to
// their new ones, all on one curve (TRAVEL, IO) from the frame after the click. The layouts are
// chosen so that no frame of a change exposes the desktop (checked on a 96 x 96 grid at 41 steps of
// each change: 0 uncovered): a window that leaves a stack comes out from behind that stack's front
// window and goes back behind it; nothing passes through the wallpaper.
//   Narrow Left / Wide Right -> Three Columns (Terminal leaves the right stack for the centre column)
//   -> Two Left / Wide Right (Terminal goes back behind the sheet; Code leaves the left stack for the
//   lower left zone) -> Narrow Left / Wide Right (Code goes back behind the chat).
// The chat stays 480 to 576 points wide throughout, under the 600 at which its sidebar appears, and
// its lines are capped at its 480-point measure (kit.tsx, CHAT_MEASURE), so it is laid out live and
// never re-wraps or re-arranges in one frame; the sheet's columns do not wrap. A
// window leaving a stack is laid out once at its size in its own zone, anchored at its bottom left:
// coming out from behind its stack's front window, or going back behind it, the part not yet
// covered is always inside that layout (so nothing re-lays out and no background shows).

type U = [number, number, number, number];
const unit = ([x, y, w, hh]: U): Rect => ({ x: x * DESK.w, y: 24 + y * (DESK.h - 24), w: w * DESK.w, h: hh * (DESK.h - 24) });
const T3 = 1 / 3;
type Win4 = "chat" | "sheet" | "terminal" | "code";
/** Each layout's zones for the windows that have one (a window without one is behind its stack's front). */
const LAYOUTS: Partial<Record<Win4, U>>[] = [
  { chat: [0, 0, 0.4, 1], sheet: [0.4, 0, 0.6, 1] }, // Narrow Left / Wide Right
  // Three Columns. The app keeps a stack in the zone with the same name (WindowLayout.swift: "left",
  // "center", "right"), so the sheet's stack goes to the right column and the new centre one takes Terminal.
  { chat: [0, 0, T3, 1], terminal: [T3, 0, T3, 1], sheet: [2 * T3, 0, T3, 1] },
  { chat: [0, 0, 0.4, 0.5], code: [0, 0.5, 0.4, 0.5], sheet: [0.4, 0, 0.6, 1] }, // Two Left / Wide Right
  { chat: [0, 0, 0.4, 1], sheet: [0.4, 0, 0.6, 1] }, // Narrow Left / Wide Right again
];
/** The stack each leaving window belongs to: it waits behind that stack's front window. */
const HOME: Record<"terminal" | "code", "sheet" | "chat"> = { terminal: "sheet", code: "chat" };

/**
 * The Layout menu's cycles: the menu bar item is clicked on `open` (a beat), the item on `choose`
 * (the next beat), and the windows travel from the frame after it (HK.lay, HK.back = `choose`).
 */
export const LAYOUT_MENU = { open: [h + 30, h + 75, h + 120], choose: [h + 45, h + 90, h + 135] };

/** Key times of the chapter (T). `lay` and `back`: the layout changes (the clicks on the Layout menu's items). */
export const HK = { lay: [h + 45, h + 90], back: h + 135, press: h + 180, release: h + 236, menu: h + 268, split: h + 300 };

/**
 * The chapter's opening beat, centred on its apex (T.shape, the camera's breath): the current
 * layout's zones are outlined over the desktop, drawn round from their top-left corners up to the
 * apex and faded over the next 9 T, before the layout hint arrives.
 */
export const INTRO = { from: h - 13.5, to: h + 13.5 };

export const zl = (seam: number): Rect => ({ x: 0, y: 24, w: seam, h: DESK.h - 24 });
const zr = (seam: number): Rect => ({ x: seam, y: 24, w: DESK.w - seam, h: DESK.h - 24 });
/** The right zone's halves after the split. */
export const RU: Rect = { x: SEAM1, y: 24, w: DESK.w - SEAM1, h: (DESK.h - 24) / 2 };
export const RL: Rect = { x: SEAM1, y: 24 + (DESK.h - 24) / 2, w: DESK.w - SEAM1, h: (DESK.h - 24) / 2 };
export const UPPER: Kind[] = ["mail", "notes", "terminal", "gallery", "calendar"];

const CHANGES = [...HK.lay, HK.back];
/**
 * A change's travel: from the frame boundary after the click, on IO over TRAVEL less half a T, so the
 * windows are seated on the beat after the click (LAND_HITS on the grid).
 */
const TRAVEL_L = DUR.TRAVEL - 0.5;
const progress = (t: number, k: number) => go(t, k + 0.5, TRAVEL_L);

/** Where window `w` is in layout `i`: its zone's window frame (under the stack's bar for the two stacks), or behind its stack. */
function frameIn(w: Win4, i: number): Rect {
  const u = LAYOUTS[i][w];
  if (w === "chat" || w === "sheet") return stackFrame(unit(u!), true);
  return u ? unit(u) : frameIn(HOME[w], i);
}
/** The zone of a stack's front window (its bar's zone) in layout `i`. */
const zoneIn = (w: "chat" | "sheet", i: number) => unit(LAYOUTS[i][w]!);
/** 0..1: how far window `w` is out of its stack (1 in its own zone) in layout `i`. */
const outIn = (w: "terminal" | "code", i: number): number => (LAYOUTS[i][w] ? 1 : 0);

/** A value through the layouts: each change on IO over TRAVEL from the frame after its click. */
function through<V>(t: number, of: (i: number) => V, mixV: (a: V, b: V, p: number) => V): V {
  let v = of(0);
  for (let k = 0; k < CHANGES.length; k++) {
    if (t < CHANGES[k] + 0.5) break;
    v = mixV(v, of(k + 1), progress(t, CHANGES[k]));
  }
  return v;
}
const rectAt = (w: Win4, t: number) => through(t, (i) => frameIn(w, i), mixRect);
const zoneAt = (w: "chat" | "sheet", t: number) => through(t, (i) => zoneIn(w, i), mixRect);
const outAt = (w: "terminal" | "code", t: number) => through<number>(t, (i) => outIn(w, i), (a, b, p) => a + (b - a) * p);

/** A leaving window's content size: its frame in its own zone, for as long as it is out (see above). */
const outLayout = (w: "terminal" | "code") => {
  const i = LAYOUTS.findIndex((l) => l[w]);
  return { w: unit(LAYOUTS[i][w]!).w, h: unit(LAYOUTS[i][w]!).h };
};

/** The window that leaves its stack in change k and is seated in its zone at the end of the travel. */
const LEAVERS: { w: "terminal" | "code"; change: number }[] = [
  { w: "terminal", change: 0 },
  { w: "code", change: 1 },
];
/** The moments those windows are seated (for the snap sound): the end of their change's travel. */
export const LAND_HITS = LEAVERS.map((l) => CHANGES[l.change] + 0.5 + TRAVEL_L);

// ---------------------------------------------------------------- the Layout menu

/** The menu bar item (Multisway's glyph, menubar.tsx): its centre in desk points. */
const ICON = { x: 1169, y: 12 };
const MENU = { row: 24, pad: 5, top: 26 };
const MAIN = { x: 1156, w: 196, items: ["Layout", "Move Window", "-", "Settings…", "Quit Multisway"] };
const SUB = { w: 236, x: MAIN.x + 4 - 236 };
/** The built-in layouts as the Layout menu lists them (docs/GUIDE.md), each with its zones for the diagram. */
const BUILT_IN: { name: string; zones: U[] }[] = [
  { name: "Equal Halves", zones: [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] },
  { name: "Narrow Left / Wide Right", zones: [[0, 0, 0.4, 1], [0.4, 0, 0.6, 1]] },
  { name: "Wide Left / Narrow Right", zones: [[0, 0, 0.6, 1], [0.6, 0, 0.4, 1]] },
  { name: "Three Columns", zones: [[0, 0, T3, 1], [T3, 0, T3, 1], [2 * T3, 0, T3, 1]] },
  { name: "Wide Center", zones: [[0, 0, 0.25, 1], [0.25, 0, 0.5, 1], [0.75, 0, 0.25, 1]] },
  { name: "Wide Left / Two Right", zones: [[0, 0, 0.6, 1], [0.6, 0, 0.4, 0.5], [0.6, 0.5, 0.4, 0.5]] },
  { name: "Two Left / Wide Right", zones: [[0, 0, 0.4, 0.5], [0, 0.5, 0.4, 0.5], [0.4, 0, 0.6, 1]] },
  { name: "Four Quarters", zones: [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]] },
  { name: "Top and Bottom", zones: [[0, 0, 1, 0.5], [0, 0.5, 1, 0.5]] },
  { name: "Tall Top / Short Bottom", zones: [[0, 0, 1, 0.7], [0, 0.7, 1, 0.3]] },
  { name: "Six Grid", zones: [[0, 0, T3, 0.5], [T3, 0, T3, 0.5], [2 * T3, 0, T3, 0.5], [0, 0.5, T3, 0.5], [T3, 0.5, T3, 0.5], [2 * T3, 0.5, T3, 0.5]] },
  { name: "Full Screen", zones: [[0, 0, 1, 1]] },
];
/** The menu items chosen in turn, and the one checked before each choice. */
const CHOSEN = [3, 6, 1];
const CHECKED = [1, 3, 6];
const mainRowY = (i: number) => MENU.top + MENU.pad + MENU.row * i + MENU.row / 2 + (i >= 3 ? 9 - MENU.row : 0);
const subRowY = (i: number) => MENU.top + MENU.pad + MENU.row * i + MENU.row / 2;
const SUB_POINT = (i: number) => ({ x: SUB.x + 128, y: subRowY(i) + 3 });
const LAYOUT_ROW = { x: MAIN.x + 62, y: mainRowY(0) + 2 };

const ZoneDiagram: React.FC<{ zones: U[]; on: boolean }> = ({ zones, on }) => (
  <div style={{ position: "relative", width: 26, height: 16, flexShrink: 0, borderRadius: 3, boxShadow: `inset 0 0 0 1px ${on ? "rgba(255,255,255,0.9)" : UI.primary(0.45)}` }}>
    {zones.map(([x, y, w, hh], i) => (
      <div key={i} style={{ position: "absolute", left: 2 + x * 22, top: 2 + y * 12, width: w * 22 - 1, height: hh * 12 - 1, borderRadius: 1.5, background: on ? "rgba(255,255,255,0.85)" : UI.primary(0.32) }} />
    ))}
  </div>
);

const menuBox: React.CSSProperties = { position: "absolute", padding: MENU.pad, borderRadius: 10, transformOrigin: "100% 0", background: "rgba(30,37,51,0.96)", boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.5)`, fontFamily: FONT, fontSize: 13, color: UI.primary(0.9) };
const rowStyle = (on: boolean): React.CSSProperties => ({ height: MENU.row, padding: "0 10px", display: "flex", alignItems: "center", gap: 9, borderRadius: 6, background: on ? C.blue600 : "transparent", color: on ? "#fff" : undefined, whiteSpace: "nowrap" });

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.25) if (pred(t)) return t;
  return to;
}

/** The menu bar item's menu and its Layout submenu, for cycle `c` (an index of LAYOUT_MENU). */
function layoutMenu(t: number, c: number, p: { x: number; y: number }): React.ReactElement | null {
  const open = LAYOUT_MENU.open[c];
  const choose = LAYOUT_MENU.choose[c];
  if (t < open || t >= choose + 0.5 + DUR.EXIT) return null;
  // Opens within a frame of the click (6 T); on the choice the item stays lit and the menus close,
  // faster than they opened (EXIT). (No blink: off and on again within 3 frames read as a strobe.)
  const shownAt = cutAt(open + 0.5);
  if (t < shownAt) return null;
  const inM = go(t, shownAt, 6);
  const outM = 1 - go(t, choose + 0.5, DUR.EXIT);
  const opacity = inM * outM;
  const scale = 0.97 + 0.03 * inM;
  const overLayout = (q: { x: number; y: number }) => q.x > MAIN.x && q.x < MAIN.x + MAIN.w && Math.abs(q.y - mainRowY(0)) < MENU.row / 2;
  const subAt = cutAt(when(open + 1, choose, (k) => overLayout(ptrAt(k))) + 0.5);
  const sub = t >= subAt;
  const subIn = go(t, subAt, 4);
  const subHover = (() => {
    if (t >= choose) return CHOSEN[c];
    if (p.x < SUB.x || p.x > SUB.x + SUB.w) return null;
    for (let i = 0; i < BUILT_IN.length; i++) if (Math.abs(p.y - subRowY(i)) < MENU.row / 2) return i;
    return null;
  })();
  const mainHover = sub ? 0 : overLayout(p) ? 0 : null;
  return (
    <div key={`layout-menu-${c}`} style={{ position: "absolute", left: 0, top: 0, opacity, zIndex: 3000 }}>
      {/* The menu bar item, highlighted while its menu is open (drawn under the bar's glyph). */}
      <div style={{ position: "absolute", left: ICON.x - 12, top: 1, width: 24, height: 22, borderRadius: 6, background: "rgba(255,255,255,0.24)" }} />
      <div style={{ ...menuBox, left: MAIN.x, top: MENU.top, width: MAIN.w, scale: String(scale) }}>
        {MAIN.items.map((label, i) =>
          label === "-" ? (
            <div key={i} style={{ height: 1, margin: "4px 8px", background: UI.separator }} />
          ) : (
            <div key={i} style={rowStyle(mainHover === i)}>
              <span style={{ flex: 1 }}>{label}</span>
              {i < 2 && <span style={{ opacity: 0.7, fontSize: 11 }}>▶</span>}
            </div>
          ),
        )}
      </div>
      {sub && (
        <div style={{ ...menuBox, left: SUB.x, top: MENU.top, width: SUB.w, opacity: subIn }}>
          {BUILT_IN.map((l, i) => (
            <div key={l.name} style={rowStyle(subHover === i)}>
              <span style={{ width: 10, fontSize: 12, fontWeight: 700 }}>{i === CHECKED[c] ? "✓" : ""}</span>
              <ZoneDiagram zones={l.zones} on={subHover === i} />
              <span>{l.name}</span>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

/** The zones of a layout, outlined: a 2.5 pt line 8 pt inside each zone, drawn round over `draw` (0..1). */
const ZoneOutlines: React.FC<{ zones: Rect[]; draw: number; opacity: number }> = ({ zones, draw, opacity }) =>
  opacity <= 0.001 || draw <= 0 ? null : (
    <svg width={DESK.w} height={DESK.h} style={{ position: "absolute", left: 0, top: 0, opacity, zIndex: 2500, overflow: "visible" }}>
      {zones.map((z, i) => {
        const w = z.w - 16;
        const hh = z.h - 16;
        const len = 2 * (w + hh) - (8 - 2 * Math.PI) * 12;
        return <rect key={i} x={z.x + 8} y={z.y + 8} width={w} height={hh} rx={12} fill="none" stroke="rgba(61,112,214,0.95)" strokeWidth={3} strokeDasharray={`${len} ${len}`} strokeDashoffset={len * (1 - Math.min(1, draw))} />;
      })}
    </svg>
  );

/** The chapter's opening outlines (also drawn by switch.tsx before the apex, when its scene still runs). */
export function shapeIntro(t: number): React.ReactElement | null {
  if (t < INTRO.from || t >= INTRO.to) return null;
  return (
    <Layer key="shape-intro" z={48}>
      <ZoneOutlines zones={zonesOf(0)} draw={go(t, INTRO.from, h - INTRO.from)} opacity={1 - go(t, h + 4.5, INTRO.to - h - 4.5)} />
    </Layer>
  );
}

/** Every zone of layout i as desk rects. */
const zonesOf = (i: number) => (Object.values(LAYOUTS[i]) as U[]).map(unit);

/** The layout step-through: the Layout menu, both stacks, and the windows that leave a stack for a new zone. */
function layoutSteps(t: number, p: { x: number; y: number }): React.ReactElement[] {
  const zoneA = zoneAt("chat", t);
  const zoneB = zoneAt("sheet", t);
  const term = outAt("terminal", t);
  const code = outAt("code", t);
  const termOn = term > 0.0005;
  const codeOn = code > 0.0005;
  // A faint outline of each new layout's zones while the windows travel to them.
  const k = CHANGES.findIndex((c) => t >= c + 0.5 && t < c + 0.5 + TRAVEL_L + 8);
  return [
    <Layer key="L" z={depth(1)}>
      {codeOn && (
        <Slot key="win-code" z={5}>
          <Win kind="code" rect={rectAt("code", t)} z={5} square={1 - code} layout={outLayout("code")} anchor="bottom" shadow={code} />
        </Slot>
      )}
      <Slot key="win-chat" z={11}>
        <Win kind="chat" rect={rectAt("chat", t)} z={10} squareTop anchor="bottom" />
      </Slot>
      <Slot key="bar-LEFT2" z={13}>
        <StackBar zone={zoneA} tabs={barTabs(LEFT2, { 2: 1 - code })} selected={3} style={0} fitCount={code > 0.5 ? 3 : 4} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      {termOn && (
        <Slot key="win-terminal" z={5}>
          <Win kind="terminal" rect={rectAt("terminal", t)} z={5} square={1 - term} layout={outLayout("terminal")} anchor="bottom" shadow={term} />
        </Slot>
      )}
      <Slot key="win-sheet" z={11}>
        <Win kind="sheet" rect={rectAt("sheet", t)} z={11} squareTop focused anchor="bottom" />
      </Slot>
      <Slot key="bar-RIGHT2" z={200}>
        <StackBar zone={zoneB} tabs={barTabs(RIGHT2, { 3: 1 - term })} selected={2} style={0} fitCount={term > 0.5 ? 5 : 6} z={13} />
      </Slot>
    </Layer>,
    <Layer key="snaps" z={depth(4)}>
      {LEAVERS.map((l, i) => (
        <SnapPulse key={l.w} t={t} at={LAND_HITS[i]} rect={unit(LAYOUTS[l.change + 1][l.w]!)} />
      ))}
    </Layer>,
    shapeIntro(t) ?? <React.Fragment key="shape-intro" />,
    <Layer key="zones" z={48}>
      {k >= 0 && <ZoneOutlines zones={zonesOf(k + 1)} draw={1} opacity={0.45 * span(t, CHANGES[k] + 0.5, CHANGES[k] + 8, 3, 8)} />}
    </Layer>,
    <Layer key="layout-menu" z={depth(6)}>
      {LAYOUT_MENU.open.map((_, c) => layoutMenu(t, c, p))}
    </Layer>,
  ];
}

// ---------------------------------------------------------------- divider and split

const tabB = tabBarTabCenter(zr(SEAM1), 6, 2);
// The pointer grabs the line 1.5 T before the press, drags it, lets go, opens the tab's menu and
// takes Split Below (kit.tsx, `ptrPath`).
const MENU_AT = { x: tabB.x + 8, y: tabB.y + 12 };
const ITEM = (i: number) => ({ x: MENU_AT.x + 96, y: MENU_AT.y + 5 + 24 * i + 12 + (i >= 2 ? 9 : 0) });
const PTR: PathKey[] = [
  [h + 14, 1010, 520],
  // The Layout menu, three times: the menu bar item 1.5 T before its click, through the Layout row
  // (the submenu opens), to the item 1.5 T before its click (kit.tsx, `ptrPath`).
  ...LAYOUT_MENU.open.flatMap((o, c): PathKey[] => [
    [o - 1.5, ICON.x + 1, ICON.y + 2, true],
    [o + 1.5, ICON.x + 1, ICON.y + 2, true],
    [o + 7, LAYOUT_ROW.x, LAYOUT_ROW.y],
    [o + 13.5, SUB_POINT(CHOSEN[c]).x, SUB_POINT(CHOSEN[c]).y, true],
    [o + 17, SUB_POINT(CHOSEN[c]).x, SUB_POINT(CHOSEN[c]).y, true],
  ]),
  // The seam: one drag from 576 to SEAM1.
  [h + 178.5, SEAM0, 470, true],
  [h + 183, SEAM0, 470, true],
  [h + 222, SEAM1, 470, true],
  [h + 240, SEAM1, 470, true],
  [h + 266.5, tabB.x + 6, tabB.y + 9, true],
  [h + 271, tabB.x + 6, tabB.y + 9, true],
  [h + 282, ITEM(0).x - 30, ITEM(0).y + 2, true],
  [h + 284, ITEM(0).x - 30, ITEM(0).y + 2, true],
  [h + 298.5, ITEM(1).x, ITEM(1).y, true],
  [h + 306, ITEM(1).x, ITEM(1).y, true],
  [h + 338, 1080, 640, true],
];
const ptr = ptrPath(PTR);
export const shapePointer = ptr;
function ptrAt(t: number) {
  return ptr(t);
}
/** The menu item under the pointer (the menu answers to the pointer, as a menu does). */
const itemAt = (p: { x: number; y: number }) => {
  if (p.x < MENU_AT.x + 5 || p.x > MENU_AT.x + 205) return null;
  for (let i = 0; i < 4; i++) if (Math.abs(p.y - ITEM(i).y) < 12) return i;
  return null;
};
/** The sheet hands the focus to the Move chapter's window as that window becomes opaque. */
const MOVE_FOCUS = openedAt(MK.open);
const seamAt = (t: number) => (t < HK.press ? SEAM0 : t < HK.release ? clamp(ptr(t).x, 300, 1100) : SEAM1);

export const SHAPE_HINTS: HintItem[] = [
  { at: h + 24, out: h + 152, label: "12 built-in layouts. Or draw your own." },
  { at: h + 164, out: h + 246, label: "One drag resizes both windows." },
  { at: h + 258, out: h + 338, label: "Split a zone from any tab." },
];

const ContextMenu: React.FC<{ x: number; y: number; opacity: number; scale: number; hover: number | null }> = ({ x, y, opacity, scale, hover }) => (
  <div style={{ position: "absolute", left: x, top: y, width: 210, padding: 5, borderRadius: 10, transformOrigin: "0 0", scale: String(scale), opacity, background: "rgba(30,37,51,0.96)", boxShadow: `inset 0 0 0 0.5px ${UI.materialStroke}, 0 18px 40px rgba(0,0,0,0.5)`, fontFamily: FONT, fontSize: 13, color: UI.primary(0.9) }}>
    {["Split Right", "Split Below", "Close Window", "Edit Zones…"].map((label, i) => (
      <React.Fragment key={label}>
        {i === 2 && <div style={{ height: 1, margin: "4px 8px", background: UI.separator }} />}
        <div style={{ height: 24, padding: "0 10px", display: "flex", alignItems: "center", borderRadius: 6, background: hover === i ? C.blue600 : "transparent", color: hover === i ? "#fff" : undefined }}>{label}</div>
      </React.Fragment>
    ))}
  </div>
);

/** The MacBook's desk from the Shape chapter until touch (a plain function: see kit.tsx, `Slot`). */
export function shapeScene(t: number, zoom: number): React.ReactElement[] {
  // The Move chapter's window opens half a beat before that chapter's apex (move.tsx, INTRO), while
  // this scene still runs (Studio.tsx draws moveScene from T.move): drawn here until then, with the
  // same keys, so it stays mounted across the hand-over.
  const early = t >= MK.open - 1 && t < T.move ? moveScene(t, zoom, Infinity) : [];
  return [...shapeOnly(t, zoom), ...early];
}

function shapeOnly(t: number, zoom: number): React.ReactElement[] {
  const pointer = <Ptr key="ptr" x={ptr(t).x} y={ptr(t).y} zoom={zoom} opacity={span(t, h + 14, h + 328, 8, 10)} pressed={Math.max(...LAYOUT_MENU.open.map((k) => pressOf(t, k, k + 2)), ...LAYOUT_MENU.choose.map((k) => pressOf(t, k, k + 2)), pressOf(t, HK.press, HK.release), pressOf(t, HK.menu, HK.menu + 2), pressOf(t, HK.split, HK.split + 2))} />;
  if (t < HK.press - 4) return [...layoutSteps(t, ptr(t)), pointer];
  const seam = seamAt(t);
  const left = zl(seam);
  const right = zr(seam);
  const p = ptr(t);
  const split = go(t, HK.split + 0.5, DUR.STEP);
  const line = span(t, HK.press - 8, HK.release + 8, 6, 8);
  const grip = span(t, HK.press, HK.release, 4, 6);
  // The menu opens within a frame of the click (6 T) and closes faster (4 T) as the item is taken.
  const menuIn = enterOf(t, HK.menu + 0.5, 6);
  const menu = { opacity: menuIn.opacity * (1 - go(t, HK.split, 4)), scale: menuIn.scale };
  const seamSplit = span(t, HK.split + 2, HK.split + 40, 8, 14);
  // Both windows are laid out live as the seam moves, as apps do: the chat's lines are capped at its
  // 480-point measure (kit.tsx, CHAT_MEASURE), so between 576 and 480 nothing in it re-wraps; the
  // sheet's columns do not wrap.

  // Split Below: the sheet slides down into the lower half, uncovering the stack's next window
  // (Terminal), which was behind it all along and takes the upper half; the sheet's tab closes in
  // the bar, which stays with the upper half, and the selection moves to Terminal.
  const sheetRect = split > 0 ? mixRect(stackFrame(right, true), RL, split) : stackFrame(right, true);
  // Terminal waits in its new frame under the sheet (all of the upper half is under the sheet when
  // the split starts), so it is simply uncovered: nothing in it moves or re-lays out.
  const termRect = stackFrame(RU, true);
  const sheetTab = 1 - split;
  return [
    <Layer key="L" z={depth(1)}>
      <Slot key="win-chat" z={11}>
        <Win kind="chat" rect={stackFrame(left, true)} z={10} squareTop anchor="bottom" />
      </Slot>
      <Slot key="bar-LEFT2" z={13}>
        <StackBar zone={left} tabs={barTabs(LEFT2)} selected={3} style={0} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      {split > 0 && (
        <Slot key="win-terminal" z={10}>
          <Win kind="terminal" rect={termRect} z={10} squareTop />
        </Slot>
      )}
      <Slot key="win-sheet" z={11}>
        <Win kind="sheet" rect={sheetRect} z={11} square={1 - split} anchor="bottom" focused={t < MOVE_FOCUS} />
      </Slot>
      <Slot key={split >= 1 ? "bar-UPPER" : "bar-RIGHT2"} z={200}>
        <StackBar
          zone={right}
          tabs={split >= 1 ? barTabs(UPPER) : barTabs(RIGHT2, { 2: sheetTab })}
          selected={split >= 1 ? 2 : 2 + split}
          style={0}
          fitCount={split > 0 ? 5 : 6}
          z={12}
          hover={t >= HK.menu - 8 && t < HK.split ? 2 : null}
        />
      </Slot>
    </Layer>,
    <Layer key="shape-over" z={depth(6)}>
      <Divider x={seam} top={24} bottom={DESK.h} opacity={line} grip={grip} />
      {seamSplit > 0 && <div style={{ position: "absolute", left: RU.x + 40, top: RL.y - 1, width: RU.w - 80, height: 2, borderRadius: 1, background: "rgba(106,155,242,0.8)", opacity: seamSplit }} />}
      {menu.opacity > 0 && <ContextMenu x={MENU_AT.x} y={MENU_AT.y} opacity={menu.opacity} scale={menu.scale} hover={t < HK.split ? itemAt(p) : 1} />}
      <SnapPulse t={t} at={HK.split + 8} rect={RL} />
    </Layer>,
    pointer,
  ];
}

// ---------------------------------------------------------------- the Studio Display's desk

/**
 * The Studio Display's interface, in its own points: the display runs at a larger scaled resolution
 * than its 1600 x 900 desk (Stage.tsx, STUDIO_UI: 1142.9 x 642.9 points), so its windows stay
 * readable when the screen is about 40 % of the frame's width, and each third of it (381 points) is
 * wide enough for its window's toolbar and title (narrower, they were cut: "Sh…", "Now pla…").
 */
export const STUDIO_DESK = { w: STUDIO_UI.w, h: STUDIO_UI.h };
const COLS = zones("threeColumns", STUDIO_DESK.w, STUDIO_DESK.h);
const SECOND: Kind[] = ["design", "map", "player"];
/** Its three windows snap in on bar 27, beats 1–3: each is seated, at rest, on its beat. */
export const SNAPS = [d + 60, d + 75, d + 90];
/** Where they were left before: loosely overlapping, as a person leaves windows. */
const LEFT_AT: Rect[] = [
  { x: 56, y: 60, w: 340, h: 404 },
  { x: 296, y: 132, w: 346, h: 388 },
  { x: 612, y: 70, w: 328, h: 420 },
].map((r) => ({ x: r.x * (STUDIO_DESK.w / 1000), y: r.y * (STUDIO_DESK.w / 1000), w: r.w * (STUDIO_DESK.w / 1000), h: r.h * (STUDIO_DESK.w / 1000) }));
/** The travel into the zone, ending on the snap. */
const SNAP_TRAVEL = 12;

/**
 * The Studio Display's desk. When it is first seen its three windows are where they were left; on
 * the band's return each one's zone lights up (as during a drag) and the window travels into it on
 * the film's curve, seated on its beat, with the snap ring. As in the opening, one per beat.
 */
export const SecondDisplay: React.FC<{ t: number }> = ({ t }) => (
  <>
    {SECOND.map((k, i) => {
      const from = SNAPS[i] - SNAP_TRAVEL;
      const a = go(t, from, SNAP_TRAVEL);
      const r = mixRect(LEFT_AT[i], COLS[i], a);
      return (
        <Layer key={k} z={depth(2 + i)}>
          <Win kind={k} rect={r} z={10 + i} focused={t >= from ? t < (SNAPS[i + 1] ?? Infinity) - SNAP_TRAVEL : i === 2} squareTop={false} />
        </Layer>
      );
    })}
    <Layer z={depth(6)}>
      {COLS.map((r, i) => (
        // Lit while its window travels in, gone by the time the window is seated (the snap ring then
        // answers the landing), so the finished three columns carry no highlight.
        <ZoneHighlight key={i} rect={r} opacity={span(t, SNAPS[i] - SNAP_TRAVEL - 2, SNAPS[i] - 7, 5, 6) * 0.9} z={5} />
      ))}
      {COLS.map((r, i) => (
        <SnapPulse key={i} t={t} at={SNAPS[i]} rect={r} radius={10} />
      ))}
    </Layer>
  </>
);

// ---------------------------------------------------------------- for the sound pass (read-only)

/**
 * Where things come to rest, for the sound pass's landing check (cues.ts): each
 * window that leaves the right stack, in the zone it first lands in (LAND_HITS order); the sheet's stack
 * (window B) after each layout change (HK.lay order); the Studio Display's windows in their columns
 * (SNAPS order, in its interface points). Reads the layouts above; changes nothing.
 */
export const LAND_RECTS: Rect[] = LEAVERS.map((l) => unit(LAYOUTS[l.change + 1][l.w]!));
export const LAYOUT_RECTS: Rect[] = HK.lay.map((_, k) => frameIn("sheet", k + 1));
export const SNAP_RECTS: Rect[] = COLS;
/** For the sound pass (read-only): how long the Studio Display's windows travel into their columns (T). */
export { SNAP_TRAVEL };
