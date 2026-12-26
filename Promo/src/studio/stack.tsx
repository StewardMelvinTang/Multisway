import React from "react";
import { clamp, envelope, mixRect, type Rect } from "../lib/motion";
import { pillStyleButton, pillTabCenter, tabBarStyleButton, tabBarTabCenter } from "../stage/StackBars";
import { barTabs, StackBar } from "./bars";
import { windowOpen } from "./open";
import { Ghost, ZoneHighlight } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { arrive, carryWin, cutAt, depth, openedAt, DUR, go, Layer, pressOf, Ptr, ptrPath, ripple, shownFrom, Slot, SnapPulse, span, zoneLight, type HintItem, type PathKey, Win } from "./kit";
import { LEFT, RIGHT, WL, WR, ZL, ZR } from "./desk";
import { T } from "./timeline";

// 0:07–0:18 — Stack (bars 5–10), forked from src/launch/stack.tsx: how the windows got there. A
// window that has just opened is Shift-dragged onto the right zone and joins its stack; a tab is
// dragged to the other zone; the style button turns the tab bars into pills, an app is clicked in
// the pill, and the button turns them back. The camera's close-up on the right stack is in camera.ts.

const s = T.stack;
const CAL0: Rect = { x: 110, y: 190, w: 610, h: (610 * WR.h) / WR.w };
const R7: Kind[] = [...RIGHT, "calendar"];
/** Right stack once the chat window has left. */
export const RIGHT2: Kind[] = ["mail", "notes", "sheet", "terminal", "gallery", "calendar"];
/** Left stack once it has joined. */
export const LEFT2: Kind[] = [...LEFT, "chat"];

const chatTab = tabBarTabCenter(ZR, 7, 3);
const barStyle = tabBarStyleButton(ZR);
const pillStyle = pillStyleButton(ZR, 6);
/**
 * The Switch chapter's opening beat (switch.tsx re-exports it as `INTRO`), defined here because it
 * starts in this chapter's last beat on the same bar: centred on the apex (T.switch, the camera's
 * breath), the right stack's six tabs light one after another, 3 T apart (kit.tsx, `ripple`).
 */
export const SWITCH_INTRO = { from: T.switch - 13.5, to: T.switch + 13.5 };
/** The ripple's per-tab highlight at time t on bar-RIGHT2 (undefined outside it). */
export const introGlow = (t: number) => (t >= SWITCH_INTRO.from - 1 && t < SWITCH_INTRO.to + 1 ? ripple(t, SWITCH_INTRO.from, RIGHT2.length, 3) : undefined);

/** The app clicked in the pill (Photos), which stays in front for the Switch chapter. */
export const PICK = 4;
const pickTab = pillTabCenter(ZR, 6, PICK, 1);

/** Key times of the chapter (T). */
export const SK = {
  open: s + 30,
  grab: s + 60,
  drop: s + 105,
  tabPress: s + 150,
  tabLift: s + 156,
  tabDrop: s + 195,
  toPill: s + 240,
  near: s + 251,
  pick: s + 270,
  toBar: s + 315,
};

// The pointer: from stop to stop on the film's curve (kit.tsx, `ptrPath`). It arrives 1.5 T (two
// to three frames) before each press and leaves 2 T after the release.
const PTR: PathKey[] = [
  [s + 34, 1150, 770],
  [s + 58.5, 420, 206, true],
  [s + 64, 420, 206, true],
  [s + 101, 1010, 300, true],
  [s + 109, 1010, 300, true],
  [s + 148.5, chatTab.x + 6, chatTab.y + 9, true],
  [s + 158, chatTab.x + 6, chatTab.y + 9, true],
  [s + 192, 300, 420, true],
  [s + 199, 300, 420, true],
  [s + 238.5, barStyle.x, barStyle.y + 3, true],
  [s + 244, barStyle.x, barStyle.y + 3, true],
  [s + 268.5, pickTab.x + 4, pickTab.y + 5, true],
  [s + 274, pickTab.x + 4, pickTab.y + 5, true],
  [s + 313.5, pillStyle.x, pillStyle.y + 3, true],
  [s + 319, pillStyle.x, pillStyle.y + 3, true],
  [s + 340, 1180, 430, true],
];
const ptr = ptrPath(PTR);
export const stackPointer = ptr;

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.5) if (pred(t)) return t;
  return to;
}
const crossIn = when(SK.grab, SK.drop, (k) => ptr(k).x > ZR.x);
const crossOut = when(SK.tabLift, SK.tabDrop, (k) => ptr(k).x < ZR.x);

export const stackApp = (t: number) => (t < openedAt(SK.open) ? "Mail" : t < cutAt(SK.tabDrop + 0.5) ? "Calendar" : t < cutAt(SK.pick + 0.5) ? "Chat" : "Gallery");

export const STACK_HINTS: HintItem[] = [
  { at: s + 44, out: s + 114, keys: ["⇧"], label: "Hold Shift. Drop it on a zone.", presses: [SK.grab] },
  { at: s + 126, out: s + 216, label: "Drag a tab to another zone." },
  { at: s + 228, out: s + 338, label: "Pill or tab bar. One click." },
];

const Zone: React.FC<{ t: number; rect: Rect; on: number; off: number; label: string }> = ({ t, rect, on, off, label }) => {
  const h = zoneLight(t, on, off);
  if (h.opacity <= 0.001) return null;
  return (
    <div style={{ position: "absolute", left: 0, top: 0, scale: String(h.scale), transformOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px` }}>
      <ZoneHighlight rect={rect} opacity={h.opacity} label={label} />
    </div>
  );
};

/** The calendar's frame when it opens: the right zone's window frame scaled to 0.706, so its content
 * (laid out once at that frame, `CAL_LAYOUT`) only scales as it travels into the zone. */
const CAL_LAYOUT = { w: WR.w, h: WR.h };
/** When the menu bar and the focus go to the calendar: the frame it is first shown, opaque. */
const CAL_FOCUS = openedAt(SK.open);
/** The answer to the pill click (Photos comes forward) and to the tab drop: within a frame. */
const PICK_AT = cutAt(SK.pick + 0.5);
const JOIN_AT = cutAt(SK.drop + 0.5);
const TABDROP_AT = cutAt(SK.tabDrop + 0.5);
/** Where the chat window starts as it grows out of the dropped tab's icon (Ghost: 44 pt icon at y - 6). */
const chatFrom = (p: { x: number; y: number }) => {
  const w = 60;
  const h = (w * WL.h) / WL.w;
  return { x: p.x - w / 2, y: p.y - 6 - h / 2, w, h };
};

/** The Stack chapter on the MacBook's desk (a plain function: see kit.tsx, `Slot`). */
export function stackScene(t: number, zoom: number): React.ReactElement[] {
  const p = ptr(t);
  // The calendar opens from the Dock (open.tsx, `windowOpen`), is carried by its title bar and lands
  // in the right zone, its content laid out once at the zone's size and scaled with its frame.
  const cal = carryWin(t, CAL0, ptr, SK.grab, SK.drop, WR);
  const open = windowOpen(t, SK.open, cal.rect);
  const joined = t >= JOIN_AT;
  const seated = t >= SK.drop + DUR.LAND;
  const moved = t >= TABDROP_AT;
  // 0 tab bar, 1 pill.
  const pill = t < SK.toBar ? go(t, SK.toPill + 0.5, DUR.STEP) : 1 - go(t, SK.toBar + 0.5, DUR.STEP);
  const pc = pill;
  const wl = mixRect(WL, ZL, pc);
  const wr = mixRect(WR, ZR, pc);
  const expansion = span(t, SK.near, SK.toBar + 0.5, DUR.STEP, DUR.STEP);
  const lift = t >= SK.tabLift && t < SK.tabDrop ? go(t, SK.tabLift, DUR.LIFT) : 0;
  const hoverTab = t >= SK.tabPress - 10 && t < SK.tabLift ? 3 : null;
  // A tab opens where the window joins (the calendar on the right, the chat on the left) and the
  // chat's tab closes on the right: each a change of width, never a second bar.
  const calTab = go(t, SK.drop, DUR.LAND);
  const chatOut = 1 - go(t, SK.tabDrop, DUR.STEP);
  const chatIn = go(t, SK.tabDrop, DUR.STEP);
  const rightTabs = !joined ? barTabs(RIGHT) : chatOut > 0 ? barTabs(R7, { 6: calTab, 3: chatOut }) : barTabs(RIGHT2);
  // The click in the pill answers at once: the selection is on Photos in the frame Photos comes forward.
  const rightSel = !joined ? 0 : chatOut > 0 ? 6 : t < PICK_AT ? 5 : PICK;
  const leftTabs = !moved ? barTabs(LEFT) : barTabs(LEFT2, { 3: chatIn });
  // The chat window grows out of the dropped icon into the left zone, opaque, over the PDF.
  const chatArriving = moved && t < SK.tabDrop + DUR.LAND;
  const chatRect = chatArriving ? arrive(t, SK.tabDrop, chatFrom(ptr(SK.tabDrop)), WL) : wl;
  const chatWin = (
    <Win
      kind="chat"
      rect={chatRect}
      z={11}
      square={chatArriving ? go(t, SK.tabDrop, DUR.LAND) : 1 - pc}
      anchor={chatArriving ? "top" : "bottom"}
      opacity={shownFrom(t, SK.tabDrop)}
      focused={t < SK.toPill}
      layout={chatArriving ? { w: WL.w, h: WL.h } : undefined}
      fit="scale"
    />
  );
  return [
    <Layer key="L" z={depth(1)}>
      {t < SK.tabDrop + DUR.LAND && (
        <Slot key="win-pdf" z={10}>
          <Win kind="pdf" rect={wl} z={10} square={1 - pc} anchor="bottom" />
        </Slot>
      )}
      {moved && !chatArriving && (
        <Slot key="win-chat" z={11}>
          {chatWin}
        </Slot>
      )}
      <Slot key="bar-LEFT2" z={13}>
        <StackBar zone={ZL} tabs={leftTabs} selected={moved ? 3 : 0} style={pc} fitCount={moved ? 4 : 3} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      {!seated && (
        <Slot key="win-mail" z={10}>
          <Win kind="mail" rect={WR} z={10} squareTop focused={t < CAL_FOCUS} />
        </Slot>
      )}
      {seated && t < PICK_AT && (
        <Slot key="win-calendar" z={11}>
          <Win kind="calendar" rect={wr} z={11} square={1 - pc} anchor="bottom" focused={t < PICK_AT && (!moved || t >= SK.toPill)} />
        </Slot>
      )}
      {t >= PICK_AT && (
        <Slot key="win-gallery" z={12}>
          <Win kind="gallery" rect={wr} z={12} square={1 - pc} anchor="bottom" focused />
        </Slot>
      )}
      <Slot key="bar-RIGHT2" z={15}>
        <StackBar
          zone={ZR}
          tabs={rightTabs}
          selected={rightSel}
          style={pc}
          expansion={expansion}
          fitCount={!joined ? 6 : chatOut > 0.5 ? 7 : 6}
          z={14}
          hover={t >= SK.pick - 10 && t < SK.pick + 3 ? PICK : hoverTab}
          closeOpacity={hoverTab !== null ? go(t, SK.tabPress - 10, 4) : 0}
          lifted={t >= SK.tabLift && t < SK.tabDrop ? 3 : null}
          styleHover={(t >= SK.toPill - 9 && t < SK.toPill + 3) || (t >= SK.toBar - 6 && t < SK.toBar + 3)}
          pressed={t >= SK.pick - 0.5 && t < SK.pick + 4 ? { index: PICK, amount: pressOf(t, SK.pick, SK.pick + 2) } : t >= SK.tabPress - 0.5 && t < SK.tabLift ? { index: 3, amount: pressOf(t, SK.tabPress, SK.tabLift + 2) } : null}
          glow={introGlow(t)}
        />
      </Slot>
    </Layer>,
    // The zone highlights sit under the window being dragged, as macOS draws its tiling preview, so a
    // window landing in its zone covers the highlight's label instead of showing it through.
    <Layer key="zones" z={depth(3)}>
      <Zone t={t} rect={ZL} on={SK.grab + 7} off={crossIn} label="Left Zone" />
      <Zone t={t} rect={ZR} on={crossIn} off={SK.drop} label="Right Zone" />
      <Zone t={t} rect={ZL} on={crossOut} off={SK.tabDrop} label="Left Zone" />
      <SnapPulse t={t} at={SK.drop + 3} rect={ZR} />
      <SnapPulse t={t} at={SK.tabDrop + 2} rect={ZL} />
    </Layer>,
    // The window that has just opened, then carried by its title bar; and the chat growing out of its tab.
    <Layer key="carry" z={depth(4)}>
      {t >= SK.open && !seated && (
        <Win
          kind="calendar"
          rect={open.rect}
          z={20}
          focused={t >= CAL_FOCUS}
          opacity={shownFrom(t, SK.open)}
          scale={open.scale}
          lift={cal.lift}
          square={joined ? go(t, SK.drop, DUR.LAND) : 0}
          layout={CAL_LAYOUT}
          fit="scale"
        />
      )}
      {chatArriving && chatWin}
    </Layer>,
    <Layer key="ghost" z={depth(7)}>
      {t >= SK.tabLift && t < SK.tabDrop + 8 && (
        <Ghost x={p.x} y={p.y} kind="chat" lift={lift || 1} titleOpacity={envelope(t, crossOut, SK.tabDrop, 5, 5)} opacity={t < SK.tabDrop ? clamp(lift * 2) : 1 - go(t, SK.tabDrop, DUR.EXIT)} />
      )}
    </Layer>,
    <Ptr
      key="ptr"
      x={p.x}
      y={p.y}
      zoom={zoom}
      opacity={span(t, s + 34, s + 333, 8, DUR.EXIT)}
      pressed={Math.max(pressOf(t, SK.grab, SK.drop), pressOf(t, SK.tabPress, SK.tabDrop), pressOf(t, SK.toPill, SK.toPill + 2), pressOf(t, SK.pick, SK.pick + 2), pressOf(t, SK.toBar, SK.toBar + 2))}
    />,
  ];
}
