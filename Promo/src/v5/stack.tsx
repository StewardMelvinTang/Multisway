import React from "react";
import {
  clamp,
  envelope,
  mixRect,
  S,
  spr,
  sprIO,
  sprTo,
  tween,
  ease,
  type SpringCfg,
} from "../lib/motion";
import { stackFrame, type Rect } from "../lib/layout";
import {
  pillGeometry,
  pillStyleButton,
  TabBar,
  tabBarStyleButton,
  tabBarTabCenter,
} from "../stage/StackBars";
import { ZoneHighlight } from "../stage/Overlays";
import { DEEP, NameCapsule } from "../stage/appglass";
import { CarriedIcon, LIFT_SPRING, LINE_FADE, LitLine, LOOK_SPRING } from "../stage/TabLift";
import { APPS, type Kind } from "../stage/apps";
import { RealLook, useLook } from "../explore/real/look";
import { onFrame, Win } from "./win";
import { SnapPulse } from "../studio/kit";
import { FULL, type ViewKey } from "./camera";
import {
  carried,
  pointerPath,
  Ptr,
  type PressSpan,
  type ChapterItem,
  type HintItem,
  type PtrKey,
} from "./kit";
import { BAR_SPRING, barTabs, StackBar, type BarTab, pillIconLeft } from "./bars";
import { Layer, type View } from "./Stage3D";
import { cutAt, OPEN_LEFT, OPEN_RIGHT, ZS } from "./open";
export { ZS };
import { STACK_T, SWITCH_T } from "./grid";
import { added, bar } from "./timeline";
import { LEFT2, RIGHT2 } from "./desk";
import { TOOLBAR, WINDOW_CORNER } from "../explore/real/mac";
import { SCENE_DESK } from "./worlds";

// Version 5, Stack (11.57 s, under the caption the grid headline has set, to 31.9 s): how the windows got there, ported
// from the landing-page cut's chapter (src/launch/stack.tsx) with its life (a carried window that lags the pointer and
// tilts with its speed, the zone lighting up, the snap, the tab drag), then a passage in the pill style.
//
// 1. A window opens from the Dock (Calendar) and is Shift-dragged onto the left zone, where it joins the stack.
// 2. The chat window's tab is dragged out of the right tab bar to the left zone, through the bass drop-out, and locks
//    on the hit out of it.
// 3. One click turns the tab bars into pills. In the right pill the pointer picks Notes; it goes to the left pill and
//    drags the Calendar's icon out of it to the right zone.
// 4. (The four added bars, timeline.ts.) It takes the same icon out of the right pill to the line between the zones. The line lights, and let go
//    there the window is out of the stack and stands free in the middle, as it was before it was put into a zone. Its red button closes it.
// 5. In the right pill the pointer picks Photos, and one click on the pill's style button turns both back into tab bars.
//
// The camera keeps the whole screen in the frame while the window and the tab are carried, and leans a few degrees toward each
// of them. As the tab locks it goes in close on the two pills, is there for the click that makes them, and stands still: the
// pointer and the selection carry that passage. It draws back once, for the free window, and is in again for Photos. Then it goes home to
// the Switch chapter's first view.
//
// What the ear hears is what the eye sees land: a press, a click's answer and a window's arrival in its zone each sit on
// an accent of the song (timeline.ts). A window needs SNAP_FOR to fly into its zone, so it is let go that much earlier; what the
// spring does after that (past the zone and back) and the ring round the window follow the accent.
//
// Membership: the Switch chapter starts from LEFT2 (pdf, browser, code, chat; chat in front) and
// RIGHT2 (mail, assistant, notes, sheet, terminal, gallery; Photos in front), in the tab bar style. Calendar
// only visits: it joins the left zone (1), Chat joins it after it (2), Calendar's icon is dragged from the left pill to the
// right zone, where it is added last (3), and taken out of there again (4). Every time is film T on the v5 bar grid.

// ---------------------------------------------------------------- the desktop

const DW = 1440;
const DH = SCENE_DESK.h;
export const ZL: Rect = { x: 0, y: 24, w: DW * 0.4, h: DH - 24 };
export const ZR: Rect = { x: DW * 0.4, y: 24, w: DW * 0.6, h: DH - 24 };
export const WL = stackFrame(ZL, true);
export const WR = stackFrame(ZR, true);
/** The stacks as this chapter leaves them (the Switch chapter's start). */
export { LEFT2, RIGHT2 };
/** Photos, picked last in the pill: in front of the right stack when Switch starts. */
export const PICK = RIGHT2.indexOf("gallery");
/** Other places in the bars. While Calendar visits a stack it comes after the apps that were there. */
const NOTES = RIGHT2.indexOf("notes");
const CHAT = OPEN_RIGHT.indexOf("chat");
const CAL_L = OPEN_LEFT.length;
const CAL_R = RIGHT2.length;

// ---------------------------------------------------------------- key times

const s = bar(7);
/** The snap: a window flies into its zone on a spring with life in it. It is there for the first time after SNAP_FOR, swings about 5 % past and comes back. */
const SNAP: SpringCfg = { w: 19, z: 0.7 };
const SNAP_FOR = (30 * (Math.PI - Math.acos(SNAP.z))) / (SNAP.w * Math.sqrt(1 - SNAP.z ** 2));
/** The Stack chapter's key times (film T). Exported for the sound pass; do not rename. */
export const SK = {
  start: s,
  /** Calendar opens from the Dock (7:3); it stands on 7:3.5. */
  open: bar(7, 3),
  /** The pointer takes its title bar with Shift held (8:2). */
  grab: bar(8, 2),
  /** Let go over the left zone, and there: it locks on the push (8:4.5). */
  drop: bar(8, 4.5) - SNAP_FOR,
  lock: bar(8, 4.5),
  /** The chat tab is pressed (9:3.5) and comes off the bar (9:4). */
  tabPress: bar(9, 3.5),
  tabLift: bar(9, 4),
  /** It sets out with the hand a little before, and is out of the bar on the accent. */
  tabOff: bar(9, 3.5) + 2.6,
  /** Let go over the left zone; the chat locks on the hit out of the bass drop-out (10:3.5). */
  tabDrop: bar(10, 3.5) - SNAP_FOR,
  tabLock: bar(10, 3.5),
  /** One click: pills (11:2). */
  toPill: bar(11, 2),
  /** The pointer comes to the right pill, which opens on its way in. */
  hoverR: bar(11, 2) + 12,
  /** Notes is picked in the pill (11:4). */
  pick1: bar(11, 4),
  /**
   * Calendar's icon is pressed in the left pill on the bar's strongest hit but one (12:2) and comes out of it on the echo of that hit, a
   * sixteenth later. So the pointer has 0.8 s for its way over from the right pill, and the eye can follow it.
   */
  grabIcon: bar(12, 2),
  iconLift: bar(12, 2.25),
  iconOff: bar(12, 2) + 1.2,
  /** Let go over the right zone; Calendar locks on the push into bar 13 (12:4.5). */
  dropIcon: bar(12, 4.5) - SNAP_FOR,
  iconLock: bar(12, 4.5),
  /**
   * From here on each step has a bar or a little less, as in the chapter's first half: 1.5 s, 1.8 s, 1.5 s, 1.8 s. (In
   * three bars, without the added ones, a step had 1.1 s: too little to follow what happens.)
   *
   * In the added bars: the same icon is pressed in the right pill (A1:3.5) and comes out of it on A1:4.
   */
  freeGrab: added(1, 3.5),
  freeLift: added(1, 4),
  freeOff: added(1, 4) - 3.4,
  /** Let go on the line between the zones; the window stands free in the middle on the phrase's strongest hit, A2:3.5. */
  freeDrop: added(2, 3.5) - SNAP_FOR,
  freeLock: added(2, 3.5),
  /** Its red button is clicked (A3:3.5). */
  freeClose: added(3, 3.5),
  /** Photos is picked, on the hit A4:3. */
  pick2: added(4, 3),
  /** One click: tab bars again (13:3). They are seen for a moment before the MacBook leaves (14:2). */
  toBar: bar(13, 3),
  /** Switch starts. */
  end: bar(15),
};

// ---------------------------------------------------------------- where things are

/**
 * Calendar as it opens: the left zone's window at 0.83 of its size (its content laid out once at that frame, so
 * it only scales on the way in), and shorter, so it stays clear of the hint chip under it for the whole drag.
 * It shows the later hours as it grows into the zone.
 */
const CAL0: Rect = { x: 840, y: 128, w: 480, h: 570 };
const GRIP = { x: CAL0.x + 214, y: CAL0.y + 15 };
/** Where the pointer lets it go: the window over the left zone. */
const LET_GO = { x: GRIP.x - CAL0.x + 38, y: GRIP.y - 30 };
const chatTab = tabBarTabCenter(ZR, OPEN_RIGHT.length, CHAT);
const barStyle = tabBarStyleButton(ZR);
/** The centre of icon i in a pill of n tabs at expansion e. */
export const pillIcon = (zone: Rect, n: number, i: number, e: number) => {
  const g = pillGeometry(zone, n, e);
  return { x: g.x + 4 + i * g.step + pillIconLeft(g.step, 16, e) + 8, y: g.y + g.row / 2 };
};
const notesR = pillIcon(ZR, RIGHT2.length, NOTES, 1);
const calL = pillIcon(ZL, LEFT2.length + 1, CAL_L, 1);
const calR = pillIcon(ZR, RIGHT2.length + 1, CAL_R, 1);
/** Where the tab and the icon are let go: over the zone, clear of its own label in the middle of it. */
const TAB_DROP = { x: 340, y: 384 };
const ICON_DROP = { x: 950, y: 372 };
const photosR = pillIcon(ZR, RIGHT2.length, PICK, 1);
const pillStyle = pillStyleButton(ZR, RIGHT2.length);
/** Where Calendar's icon is let go the second time: on the line. The window stands centred on it, at the size it had before it was put into a zone. */
const LINE_DROP = { x: ZR.x + 2, y: 385 };
export const FREE: Rect = { x: LINE_DROP.x - CAL0.w / 2, y: LINE_DROP.y - CAL0.h / 2, w: CAL0.w, h: CAL0.h };
/** The free window's red button (mac.tsx, `TrafficLights`), in a window drawn at this share of its size. */
const FREE_K = CAL0.w / WL.w;
const RED = { x: FREE.x + 25 * FREE_K, y: FREE.y + (TOOLBAR / 2) * FREE_K };

// ---------------------------------------------------------------- the pointer

/** Where the pointer leaves the left zone for the right, and the other way: the zone it enters lights up. */
const SEAM = ZR.x;
const KEYS: PtrKey[] = [
  [SK.open + 4, 1285, 770],
  [SK.grab - 6, GRIP.x, GRIP.y, true],
  [SK.grab + 2, GRIP.x, GRIP.y, true],
  [bar(8, 3), SEAM, 132],
  [SK.drop - 3, LET_GO.x, LET_GO.y, true],
  [SK.lock + 9, LET_GO.x, LET_GO.y, true],
  [SK.tabPress - 5, chatTab.x + 6, chatTab.y + 8, true],
  [SK.tabPress + 2, chatTab.x + 6, chatTab.y + 8, true],
  [SK.tabLift, chatTab.x - 10, chatTab.y + 28],
  [bar(10, 2), SEAM, 292],
  [SK.tabDrop - 4, TAB_DROP.x, TAB_DROP.y, true],
  [SK.tabLock, TAB_DROP.x, TAB_DROP.y, true],
  [SK.toPill - 5, barStyle.x, barStyle.y + 1, true],
  [SK.toPill + 4, barStyle.x, barStyle.y + 1, true],
  // (Under the pills on the way to them, not through the menu bar.)
  [SK.toPill + 13.5, 1085, 98],
  [SK.pick1 - 4, notesR.x + 9, notesR.y + 7, true],
  [SK.pick1 + 1.5, notesR.x + 9, notesR.y + 7, true],
  // (Under the pills on this way too.)
  [SK.pick1 + 13, 618, 92],
  [SK.grabIcon - 1, calL.x + 9, calL.y + 7, true],
  [SK.grabIcon + 0.8, calL.x + 9, calL.y + 7, true],
  [SK.iconLift + 0.4, calL.x + 24, calL.y + 30],
  [bar(12, 3) + 1.6, SEAM, 236],
  [SK.dropIcon - 1.5, ICON_DROP.x, ICON_DROP.y, true],
  // (Up to the closed pill, which opens under it, and along it to the icon.)
  [SK.iconLock + 10, ICON_DROP.x, ICON_DROP.y, true],
  [SK.iconLock + 23, 1082, 66],
  [SK.freeGrab - 4, calR.x + 9, calR.y + 7, true],
  [SK.freeGrab + 1.5, calR.x + 9, calR.y + 7, true],
  [SK.freeLift, calR.x - 36, calR.y + 34],
  [SK.freeLift + 8.8, 950, 268],
  [SK.freeLift + 17.6, 632, 368],
  [SK.freeLift + 27, LINE_DROP.x, LINE_DROP.y, true],
  [SK.freeLock + 21, LINE_DROP.x, LINE_DROP.y, true],
  [SK.freeClose - 4, RED.x + 1, RED.y + 1.5, true],
  [SK.freeClose + 3, RED.x + 1, RED.y + 1.5, true],
  [SK.freeClose + 11, RED.x + 1, RED.y + 1.5, true],
  [SK.pick2 - 16, 1062, 74],
  [SK.pick2 - 5, photosR.x + 9, photosR.y + 7, true],
  [SK.pick2 + 5, photosR.x + 9, photosR.y + 7, true],
  [SK.toBar - 6, pillStyle.x, pillStyle.y + 1, true],
  [SK.toBar + 4, pillStyle.x, pillStyle.y + 1, true],
  [SK.toBar + 30, 1180, 560, true],
];
/** A click whose answer comes at `t`: the button is down as it does. */
const tap = (t: number): PressSpan => [t - 2, t + 1.5];
export const STACK_POINTER = pointerPath(KEYS, [
  [SK.grab - 1, SK.drop],
  [SK.tabPress - 1, SK.tabDrop],
  tap(SK.toPill),
  tap(SK.pick1),
  [SK.grabIcon - 1, SK.dropIcon],
  [SK.freeGrab - 1, SK.freeDrop],
  tap(SK.freeClose),
  tap(SK.pick2),
  tap(SK.toBar),
]);
const ptr = STACK_POINTER.at;
/** The pointer's visibility: in as Calendar opens, out after the last click. */
const ptrOpacity = (t: number) =>
  Math.min(
    tween(t, SK.open + 4, SK.open + 14),
    1 - tween(t, SK.toBar + 16, SK.toBar + 30, ease.inOutCubic),
  );

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.1) if (pred(t)) return t;
  return to;
}
/** Weight: the carried window lags and tilts (kit.tsx, `carried`). */
const calCarry = carried(ptr, SK.grab, SK.drop);
/** Calendar hangs level again before it lands: its tilt goes as the hand slows over the zone. */
const calLevel = (t: number) => 1 - tween(t, SK.drop - 10, SK.drop - 2);
/** When the zones light: as the pointer crosses into them, as in the app. */
const crossL = when(SK.grab, SK.drop, (k) => ptr(k).x < SEAM);
const crossChat = when(SK.tabLift, SK.tabDrop, (k) => ptr(k).x < SEAM);
const crossR = when(SK.iconLift, SK.dropIcon, (k) => ptr(k).x > SEAM);
/** For the sound pass: the zones light at these times. */
export const STACK_ZONES = { left: crossL, chat: crossChat, right: crossR };

const chatCarry = carried(ptr, SK.tabOff, SK.tabDrop, {
  tilt: 0.5,
  maxTilt: 9,
});
const iconCarry = carried(ptr, SK.iconOff, SK.dropIcon, {
  tilt: 0.5,
  maxTilt: 9,
});
// (The longest and fastest way of the three: on the others' spring it hung a finger's width behind the arrow and looked towed.)
const freeCarry = carried(ptr, SK.freeOff, SK.freeDrop, {
  w: 1.7,
  z: 0.62,
  tilt: 0.5,
  maxTilt: 9,
});
/** The line between the zones lights as the pointer comes within 40 points of it, as in the app. */
const NEAR = 40;
const nearLine = when(SK.freeLift, SK.freeDrop, (k) => ptr(k).x < SEAM + NEAR);
/** For the sound pass: it lights then, and goes out as the icon is let go (`SK.freeDrop`). */
export const STACK_LINE = nearLine;

// ---------------------------------------------------------------- state over time

/** The bars answer a click on the style button this much after it (a frame and a half): the button is seen to go down before it moves away. */
export const ANSWER = 0.75;
/** 0 tab bar, 1 pill. */
const styleAt = (t: number) =>
  t < SK.toBar + ANSWER ? spr(t, SK.toPill + ANSWER, BAR_SPRING.style) : 1 - spr(t, SK.toBar + ANSWER, BAR_SPRING.style);
/** Each pill's expansion: it opens while the pointer rests on it. */
const expandR = (t: number) =>
  Math.max(
    sprIO(t, SK.hoverR, SK.pick1 + 9, BAR_SPRING.open, BAR_SPRING.close),
    sprIO(t, SK.iconLock + 21.5, SK.freeDrop + 2, BAR_SPRING.open, BAR_SPRING.close),
    sprIO(t, SK.pick2 - 16, SK.end, BAR_SPRING.open, BAR_SPRING.close),
  );
const expandL = (t: number) =>
  sprIO(t, SK.grabIcon - 10.6, SK.iconLift + 5, BAR_SPRING.open, BAR_SPRING.close);

/** A tab joining (0 -> 1) or leaving (1 -> 0). */
const join = (t: number, at: number) => spr(t, at, BAR_SPRING.join);
const leave = (t: number, at: number) => 1 - spr(t, at, BAR_SPRING.join);

function leftTabs(t: number): {
  tabs: BarTab[];
  selected: number;
  fit: number;
} {
  if (t < SK.drop) return { tabs: barTabs(OPEN_LEFT), selected: 0, fit: 3 };
  const cal = t < SK.dropIcon ? join(t, SK.drop) : leave(t, SK.dropIcon);
  const list: BarTab[] = [...barTabs(OPEN_LEFT)];
  if (cal > 0.002) list.push({ kind: "calendar", weight: clamp(cal) });
  if (t >= SK.tabDrop)
    list.push({ kind: "chat", weight: clamp(join(t, SK.tabDrop)) });
  const chatIndex = list.findIndex((x) => x.kind === "chat");
  const selected =
    t < SK.tabDrop
      ? sprTo(
          t,
          [
            [SK.drop - 1, 0],
            [SK.drop, 3],
          ],
          S.ui,
        )
      : chatIndex < 0
        ? 3
        : t < SK.tabDrop + 30
          ? sprTo(
              t,
              [
                [SK.tabDrop - 1, 3],
                [SK.tabDrop, chatIndex],
              ],
              S.ui,
            )
          : chatIndex;
  return {
    tabs: list,
    selected,
    fit: t < SK.tabDrop ? 4 : t < SK.dropIcon ? 5 : 4,
  };
}

function rightTabs(t: number): {
  tabs: BarTab[];
  selected: number;
  fit: number;
} {
  const list: BarTab[] = [];
  const chat = t < SK.tabDrop ? 1 : leave(t, SK.tabDrop);
  for (const k of OPEN_RIGHT) {
    if (k === "chat") {
      if (chat > 0.002) list.push({ kind: "chat", weight: chat });
    } else list.push({ kind: k });
  }
  const cal = t < SK.dropIcon ? 0 : t < SK.freeDrop ? join(t, SK.dropIcon) : leave(t, SK.freeDrop);
  if (cal > 0.002) list.push({ kind: "calendar", weight: clamp(cal) });
  const selected =
    t < SK.pick1
      ? 0
      : sprTo(
          t,
          [
            [SK.pick1 - 1, 0],
            [SK.pick1, NOTES],
            [SK.dropIcon, CAL_R],
            // (The last one has left: the first is in front, as in the app.)
            [SK.freeDrop, 0],
            [SK.pick2, PICK],
          ],
          S.ui,
        );
  return {
    tabs: list,
    selected,
    fit: RIGHT2.length + (t < SK.tabDrop || (t >= SK.dropIcon && t < SK.freeDrop) ? 1 : 0),
  };
}

/** The app named in the menu bar. */
export const stackApp = (t: number) => {
  const k: Kind =
    t < cutAt(SK.open)
      ? "mail"
      : t < onFrame(SK.tabDrop)
        ? "calendar"
        : t < onFrame(SK.pick1)
          ? "chat"
          : t < onFrame(SK.dropIcon)
            ? "notes"
            : t < onFrame(SK.freeClose + ANSWER)
              ? "calendar"
              : t < onFrame(SK.pick2)
                ? "mail"
                : "gallery";
  return APPS[k].app;
};

// ---------------------------------------------------------------- camera

/** Close on the two pills, both whole in the frame at every size, the caption line clear above the lid. */
export const PILLS: Partial<View> = { x: 720, y: 322, zoom: 1.2, rx: 5, ry: 0, z: 0, sx: 960, sy: 620 };
/** Back out as Calendar is taken to the line: the pills, the line and the whole of the free window, a few degrees towards the middle it stands in, the lid's top below the caption. */
const LINE: Partial<View> = { x: 706, y: 430, zoom: 0.96, rx: 2, ry: 2.8, sx: 960, sy: 616 };
/** The push in on the pills: from the tab's landing; all but the last hundredth is over by the click (`toPill`). For the sound pass. */
export const PUSH = { from: SK.tabLock, to: SK.toPill + 6 };
/**
 * The camera keys (film T). Through the window's and the tab's way across, the whole screen stays in frame, the camera
 * leaning a few degrees toward each action. Then in close on the pills, where it stays; then home to the Switch chapter's first view.
 */
export const STACK_VIEW: ViewKey[] = [
  [SK.grab - 4, { x: 750, y: 448, zoom: 0.93, rx: 0.8, ry: -2, sx: 960, sy: 636 }],
  [SK.lock + 10, { x: 660, y: 446, zoom: 0.94, rx: 1.5, ry: 3.5, sx: 960, sy: 640 }],
  [SK.tabPress - 2, { x: 770, y: 446, zoom: 0.94, rx: 1, ry: -2.5 }],
  [PUSH.from, { x: 690, y: 444, zoom: 0.94, rx: 1.1, ry: 1.6 }],
  [PUSH.to, PILLS],
  // It sets out as the icon comes out of the pill and settles as the window stands.
  [SK.freeLift - 3, PILLS],
  [SK.freeLock + 5, LINE],
  [SK.freeClose + 2, LINE],
  [SK.pick2 - 3, PILLS],
  [SK.toBar + 4, PILLS],
  // (It is on its way out to both tab bars as the MacBook leaves for the next headline: grid.ts, `SWITCH_T`.)
  [SK.toBar + 53, FULL],
];

/** Taken over from the grid headline, and gone upwards as the next one starts (grid.ts). */
export const STACK_CAPTION: ChapterItem[] = [
  { at: STACK_T.docked - 60, from: STACK_T.docked, out: SWITCH_T.start, lift: true, word: "Stack", rest: "windows from any app" },
];

/** The hint chips: the old cut's three, and one new for the drag out of a pill. The click back to tab bars needs none: its hint has been read. */
export const STACK_HINTS: HintItem[] = [
  {
    at: SK.open + 10,
    out: SK.lock + 5,
    keys: ["⇧"],
    label: "Hold Shift, drop it on a zone",
    // Down until the drop: the drag snaps only while it is held.
    holds: [[SK.grab - 3, SK.lock]],
  },
  {
    at: SK.lock + 17,
    out: SK.tabLock + 2,
    label: "Drag a tab to another zone",
  },
  {
    at: SK.toPill - 17,
    out: SK.pick1 + 2,
    label: "Pill or tab bar, one click",
  },
  {
    at: SK.pick1 + 14,
    out: SK.iconLock + 12,
    label: "Drag an icon to another zone",
  },
  {
    at: SK.freeGrab - 14,
    out: SK.freeLock + 22,
    label: "Drop between zones to unstack",
  },
];

// ---------------------------------------------------------------- drawing

const Zone: React.FC<{
  t: number;
  rect: Rect;
  on: number;
  off: number;
  /** Its name in the middle; none under a window that would hide half of it. It is gone at `off`, before the window grows over it. */
  label?: string;
}> = ({ t, rect, on, off, label }) => {
  const o = envelope(t, on, off, 6, 5, ease.outCubic, ease.inOutCubic);
  if (o <= 0.001) return null;
  const k = 0.965 + 0.035 * clamp(spr(t, on, S.ui), 0, 1.04);
  return (
    <div
      style={{
        ...DEEP,
        position: "absolute",
        left: 0,
        top: 0,
        scale: String(k),
        transformOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px`,
      }}
    >
      <ZoneHighlight rect={rect} opacity={o} />
      {label && (
        <NameCapsule centred x={rect.x + rect.w / 2} y={rect.y + rect.h / 2} text={label} show={Math.min(o, 1 - tween(t, off - 2.5, off - 0.5, ease.inOutCubic))} />
      )}
    </div>
  );
};

/** How high the pointer's hand is: up as it picks a tab or an icon out of a bar, down as it lets go. */
const reach = (t: number) => clamp(Math.max(sprIO(t, SK.tabLift, SK.tabDrop, S.ui, S.soft), sprIO(t, SK.iconLift, SK.dropIcon, S.ui, S.soft), sprIO(t, SK.freeLift, SK.freeDrop, S.ui, S.soft)));

/** A window that grows out of a dropped icon into its frame (laid out once at the frame's size, so it only scales). */
function grown(
  t: number,
  at: number,
  from: { x: number; y: number },
  to: Rect,
) {
  const p = spr(t, at, SNAP);
  const w0 = 64;
  const h0 = (w0 * to.h) / to.w;
  const a = { x: from.x - w0 / 2, y: from.y - 6 - h0 / 2, w: w0, h: h0 };
  return { rect: mixRect(a, to, p), square: clamp(p), cast: inFlight(t, at), done: t > at + 24 };
}
/** The shadow of a window that flies out of a dropped icon: it comes up over eleven frames and closes under the window over the next twenty-three, as it lies down in its zone, where none is drawn. */
const inFlight = (t: number, at: number) => {
  const k = tween(t, at, at + 5.5) * (1 - tween(t, at + SNAP_FOR, at + SNAP_FOR + 11.5));
  return `0 0 0 0.5px rgba(0,0,0,0.22), 0 18px 48px rgba(0,0,0,${(0.26 * k).toFixed(4)}), 0 5px 14px rgba(0,0,0,${(0.14 * k).toFixed(4)})`;
};

/** How long the free window takes to close (T; six frames): it draws together, whole and solid, and is gone. A fade would show two windows' content through each other. */
const SHUT_FOR = 3;
/** How faint the carried icon is over the zone it comes from: in the app it fades to 40 % there (1); here a little over half of that, so that the eye can follow it. */
const FAINT = 0.45;
/** A free window's shadow, `k` of it: it stands clear of the white windows under it. */
const freeShadow = (k: number) =>
  `0 0 0 0.75px rgba(0,0,0,${(0.2 * k).toFixed(4)}), 0 3px 10px rgba(0,0,0,${(0.16 * k).toFixed(4)}), 0 14px 40px rgba(0,0,0,${(0.28 * k).toFixed(4)}), 0 34px 90px rgba(0,0,0,${(0.24 * k).toFixed(4)})`;
/** The signs on the free window's three buttons, there while the pointer is on them, as on a Mac; the red one darkens as it is pressed. */
const Lights: React.FC<{ shown: number; pressed: number }> = ({ shown, pressed }) =>
  shown <= 0.01 ? null : (
    <svg width={64} height={14} viewBox="0 0 64 14" style={{ position: "absolute", left: RED.x - 7, top: RED.y - 7, zIndex: 30, overflow: "visible", opacity: shown }}>
      <circle cx={7} cy={7} r={7 * FREE_K} fill="#000" opacity={0.22 * pressed} />
      <g transform={`translate(7 7) scale(${FREE_K})`} fill="none" stroke="rgba(0,0,0,0.6)" strokeWidth={1.5} strokeLinecap="round">
        <path d="M-2.5 -2.5L2.5 2.5M2.5 -2.5L-2.5 2.5" />
        <path d="M20 0H26" />
        <path d="M46 -3V3M43 0H49" />
      </g>
    </svg>
  );

/**
 * The right stack's windows without their macOS shadow, as the Switch chapter draws them: it would
 * fall across the left stack's window, which the tiled layout does not show (and Switch has none).
 */
export const NoShadow: React.FC<{ children: React.ReactNode }> = ({
  children,
}) => {
  const look = useLook();
  return (
    <RealLook.Provider value={look ? { ...look, shadow: 0 } : null}>
      {children}
    </RealLook.Provider>
  );
};

/** The screen's rectangle under the menu bar: shadows of the tiled windows stop at the bezel, as they do under the plate. */
export const Clip: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <div style={{ position: "absolute", left: 0, top: 24, width: DW, height: DH - 24, overflow: "hidden", borderRadius: "0 0 12px 12px" }}>
    <div style={{ position: "absolute", left: 0, top: -24, width: DW, height: DH }}>{children}</div>
  </div>
);

/**
 * From here (both bars at rest in the tab bar style, the camera on its way home) the bars are drawn
 * by the shared TabBar, as the Switch chapter draws them, so nothing changes at the cut. Before, by
 * v5's StackBar, which can be a tab bar, a pill or anything between (the two differ by a fraction
 * of a point in where they put the icons: the swap is made while the camera moves).
 */
export const BARS_AT_REST = cutAt(SK.toBar + 22);

/** When the left stack leaves the depth pass for the screen's plane (flat, the camera moving home): the Switch chapter draws it there. */
export const LEFT_FLAT_AT = cutAt(bar(14, 3));

/** The left stack's front window(s) at time t. */
function leftWindows(t: number, wl: Rect, pc: number): React.ReactElement[] {
  const out: React.ReactElement[] = [];
  const calSeated = t >= SK.drop + 22;
  const chat =
    t >= onFrame(SK.tabDrop)
      ? grown(t, SK.tabDrop, ptr(SK.tabDrop), WL)
      : null;
  if (!calSeated)
    out.push(
      <Win
        key="win-pdf"
        kind="pdf"
        rect={wl}
        z={10}
        square={1 - pc}
        anchor="bottom"
      />,
    );
  if (calSeated && !(chat && chat.done))
    out.push(
      <Win
        key="win-calendar-L"
        kind="calendar"
        rect={wl}
        z={11}
        square={1 - pc}
        anchor="bottom"
        focused={!chat}
      />,
    );
  if (chat) {
    out.push(
      chat.done ? (
        <Win
          key="win-chat"
          kind="chat"
          rect={wl}
          z={12}
          square={1 - pc}
          anchor="bottom"
          focused={t < onFrame(SK.pick1)}
        />
      ) : (
        <Win
          key="win-chat"
          kind="chat"
          rect={chat.rect}
          z={12}
          square={chat.square}
          layout={{ w: WL.w, h: WL.h }}
          fit="scale"
          focused
          cast={chat.cast}
        />
      ),
    );
  }
  return out;
}

/** The left stack and its bar, wherever they are drawn. */
function leftStack(t: number): React.ReactElement[] {
  const pc = styleAt(t);
  const wl = mixRect(WL, ZL, pc);
  const L = leftTabs(t);
  // Pale from the moment its icon is in the hand until its tab has closed: at the drop it must not light up again.
  const lifted = t >= SK.iconOff ? L.tabs.findIndex((x) => x.kind === "calendar") : null;
  const pressCal = STACK_POINTER.press(t);
  return [
    <Layer key="front-L" z={ZS.left}>
      <Clip>{leftWindows(t, wl, pc)}</Clip>
    </Layer>,
    <Layer key="bar-L" z={ZS.barL}>
      {t >= BARS_AT_REST ? (
        <TabBar zone={ZL} tabs={LEFT2} selected={3} z={12} />
      ) : (
        <StackBar
          zone={ZL}
          tabs={L.tabs}
          selected={L.selected}
          style={pc}
          expansion={expandL(t)}
          fitCount={L.fit}
          z={12}
          hover={t >= SK.grabIcon - 4.2 && t < SK.iconLift + 5 ? CAL_L : null}
          hoverShow={over(t, SK.grabIcon - 4.2, SK.iconLift)}
          lifted={lifted !== null && lifted >= 0 ? lifted : null}
          pressed={
            t >= SK.grabIcon - 0.5 && t < SK.iconLift + 4
              ? { index: CAL_L, amount: clamp(pressCal) }
              : null
          }
        />
      )}
    </Layer>,
  ];
}

/** The entries of the right bar the pointer comes to: which, from, to. */
const HOVERS: [index: number, from: number, to: number][] = [
  [CHAT, SK.tabPress - 8, SK.tabLift],
  [NOTES, SK.pick1 - 8, SK.pick1 + 3],
  [CAL_R, SK.freeGrab - 6, SK.freeLift],
  [PICK, SK.pick2 - 8, SK.pick2 + 3],
];
export const over = (t: number, from: number, to: number) => envelope(t, from, to, 4, 5);

/** The right stack's front window at time t (Mail, Notes, Calendar arriving, Mail again when it has been taken out, Photos). */
function rightWindows(t: number, wr: Rect, pc: number): React.ReactElement[] {
  const out: React.ReactElement[] = [];
  const notesAt = onFrame(SK.pick1);
  const calAt = onFrame(SK.dropIcon);
  const freeAt = onFrame(SK.freeDrop);
  const galAt = onFrame(SK.pick2);
  const pop = (at: number) => 0.985 + 0.015 * clamp(spr(t, at, S.ui), 0, 1.02);
  const cal = t >= calAt ? grown(t, SK.dropIcon, ptr(SK.dropIcon), ZR) : null;
  if (t < notesAt + 8 || (t >= freeAt && t < galAt + 8))
    out.push(
      <Win
        key="win-mail"
        kind="mail"
        rect={wr}
        z={10}
        square={1 - pc}
        anchor="bottom"
        focused={t < cutAt(SK.open) || (t >= onFrame(SK.freeClose + ANSWER) && t < galAt)}
      />,
    );
  if (t >= notesAt && !(cal && cal.done))
    out.push(
      <Win
        key="win-notes"
        kind="notes"
        rect={wr}
        z={11}
        square={1 - pc}
        anchor="bottom"
        focused={t < calAt}
        scale={pop(notesAt)}
      />,
    );
  if (cal && t < freeAt) {
    out.push(
      cal.done ? (
        <Win
          key="win-calendar-R"
          kind="calendar"
          rect={wr}
          z={12}
          square={1 - pc}
          anchor="bottom"
          focused
        />
      ) : (
        <Win
          key="win-calendar-R"
          kind="calendar"
          rect={cal.rect}
          z={12}
          square={cal.square * (1 - pc)}
          layout={{ w: ZR.w, h: ZR.h }}
          fit="scale"
          focused
          cast={cal.cast}
        />
      ),
    );
  }
  if (t >= galAt)
    out.push(
      <Win
        key="win-gallery"
        kind="gallery"
        rect={wr}
        z={13}
        square={1 - pc}
        anchor="bottom"
        focused
        scale={pop(galAt)}
      />,
    );
  return out;
}

/**
 * The chapter above the screen's plane (Stage3D's `over` pass): the right stack (always here, as the
 * Switch chapter has it), the left stack until LEFT_FLAT_AT, the bars, the zones, the carried
 * window and icons, and the pointer. A plain function returning keyed layers, so the opening's
 * stacks and bars keep their elements across the cut (same keys).
 */
export function stackOver(t: number, zoom: number): React.ReactElement[] {
  const p = ptr(t);
  const pc = styleAt(t);
  const wr = mixRect(WR, ZR, pc);
  const R = rightTabs(t);
  const press = STACK_POINTER.press(t);
  const out: React.ReactElement[] = [];
  if (t < LEFT_FLAT_AT) out.push(...leftStack(t));
  // The app that is in the hand, or has just been let go: pale until its tab has closed.
  const taken: Kind | null = t >= SK.freeOff ? "calendar" : t >= SK.tabOff && t < SK.dropIcon ? "chat" : null;
  const left = taken ? R.tabs.findIndex((x) => x.kind === taken) : -1;
  const lifted = left >= 0 ? left : null;
  const hovered = HOVERS.find(([, from, to]) => t >= from && t < to + 5);
  out.push(
    <Layer key="front-R" z={ZS.right}>
      <NoShadow>
        <Clip>{rightWindows(t, wr, pc)}</Clip>
      </NoShadow>
    </Layer>,
    <Layer key="bar-R" z={ZS.barR}>
      {t >= BARS_AT_REST ? (
        <TabBar zone={ZR} tabs={RIGHT2} selected={PICK} z={12} />
      ) : (
        <StackBar
          zone={ZR}
          tabs={R.tabs}
          selected={R.selected}
          style={pc}
          expansion={expandR(t)}
          fitCount={R.fit}
          z={14}
          hover={hovered?.[0] ?? null}
          hoverShow={hovered ? over(t, hovered[1], hovered[2]) : 0}
          closeOpacity={over(t, SK.tabPress - 8, SK.tabLift - 3)}
          lifted={lifted}
          plain={envelope(t, SK.toBar + ANSWER, SK.toBar + ANSWER + 7, 1.5, 5)}
          styleHover={Math.max(over(t, SK.toPill - 8, SK.toPill + 4), over(t, SK.toBar - 8, SK.toBar + 4))}
          pressed={
            t >= SK.tabPress - 0.5 && t < SK.tabLift + 3
              ? { index: CHAT, amount: clamp(press) }
              : t >= SK.pick1 - 0.5 && t < SK.pick1 + 8
                ? { index: NOTES, amount: clamp(press) }
                : t >= SK.freeGrab - 0.5 && t < SK.freeLift + 4
                  ? { index: CAL_R, amount: clamp(press) }
                : t >= SK.pick2 - 0.5 && t < SK.pick2 + 8
                  ? { index: PICK, amount: clamp(press) }
                  : null
          }
        />
      )}
    </Layer>,
  );
  // The zones light while something is carried over them, under the carried thing.
  out.push(
    <Layer key="zones" z={ZS.zones}>
      <Zone t={t} rect={ZL} on={crossL} off={SK.drop} />
      <Zone t={t} rect={ZL} on={crossChat} off={SK.tabDrop} label="Left Zone" />
      <Zone t={t} rect={ZR} on={crossR} off={SK.dropIcon} label="Right Zone" />
      {/* The line between them, when the icon comes near it: let go there, the window is free. No zone is lit then. */}
      <LitLine at={SEAM} from={24} to={DH} show={envelope(t, STACK_LINE, SK.freeDrop, LINE_FADE, LINE_FADE)} />
      {/* The ring round a window that has just landed, on the glass only: never on the bezel. */}
      <div style={{ position: "absolute", left: 0, top: 0, width: DW, height: DH, overflow: "hidden", borderRadius: 12, zIndex: 2600 }}>
        <SnapPulse t={t} at={SK.lock} rect={WL} radius={WINDOW_CORNER} />
        <SnapPulse t={t} at={SK.tabLock} rect={WL} radius={WINDOW_CORNER} />
        <SnapPulse t={t} at={SK.iconLock} rect={ZR} radius={WINDOW_CORNER} />
      </div>
    </Layer>,
  );
  // Calendar: opens from the Dock, carried by its title bar with weight, snaps into the left zone.
  if (t >= cutAt(SK.open) && t < SK.drop + 22) {
    // It starts small, half way to the Dock, and is solid from its first frame; it first stands on 7:3.5, and swings a little past.
    const o = spr(t, SK.open, { w: 15, z: 0.7 });
    const c = calCarry(t);
    const k = 0.5 * (1 - o);
    const at = {
      ...CAL0,
      x: CAL0.x + c.dx + (720 - (CAL0.x + CAL0.w / 2)) * k,
      y: CAL0.y + c.dy + (SCENE_DESK.h - (CAL0.y + CAL0.h / 2)) * k,
    };
    const snap = t < SK.drop ? 0 : spr(t, SK.drop, SNAP);
    const rect = mixRect(at, WL, snap);
    const scale = (0.45 + 0.55 * o) * (1 + 0.012 * c.lift);
    out.push(
      <Layer key="carry-cal" z={ZS.carry + 26 * c.lift}>
        <Clip>
          <div
            style={{
              position: "absolute",
              left: 0,
              top: 0,
              transformOrigin: `${p.x}px ${p.y}px`,
              rotate: `${c.tilt * calLevel(t)}deg`,
            }}
          >
            {/* Picked up: a deeper shadow under it and a close, dark one along its edge, so a white window stands clear of the white ones behind it. Both go as it docks. */}
            {c.lift > 0.01 && (
              <div
                style={{
                  position: "absolute",
                  left: rect.x,
                  top: rect.y,
                  width: rect.w,
                  height: rect.h,
                  borderRadius: WINDOW_CORNER,
                  scale: String(scale),
                  boxShadow: `0 0 0 0.75px rgba(0,0,0,${(0.12 * c.lift).toFixed(3)}), 0 ${2 + 2 * c.lift}px ${6 + 4 * c.lift}px rgba(0,0,0,${(0.24 * c.lift).toFixed(3)}), 0 ${18 + 22 * c.lift}px ${40 + 40 * c.lift}px rgba(0,0,0,${(0.26 * c.lift).toFixed(3)}), 0 ${6 + 6 * c.lift}px ${16 + 12 * c.lift}px rgba(0,0,0,${(0.2 * c.lift).toFixed(3)})`,
                }}
              />
            )}
            <Win
              kind="calendar"
              rect={rect}
              z={20}
              focused
              scale={scale}
              // Its shadow closes under it as it lies down: the seated window's own falls under the right stack.
              shadow={1 - tween(t, SK.lock - 1, SK.lock + 11, ease.inOutCubic)}
              lift={c.lift}
              square={clamp(snap * 1.2)}
              layout={{ w: WL.w, h: WL.h }}
              fit="scale"
            />
          </div>
        </Clip>
      </Layer>,
    );
  }
  // The tab and the icon being dragged: the app's icon under the pointer with its window's title below, with weight. Faint over the zone it
  // comes from, large over the other one (from `cross` on), and an outline of a free window at the line (`line`).
  const ghost = (
    key: string,
    kind: Kind,
    lift0: number,
    drop: number,
    cross: number,
    carry: ReturnType<typeof chatCarry>,
    line = false,
  ) => {
    if (t < lift0 || t >= drop + 8) return;
    const lift = spr(t, lift0, LIFT_SPRING);
    const there = spr(t, cross, LOOK_SPRING);
    const g = ptr(lift0);
    out.push(
      <Layer key={key} z={ZS.ghost + 18 * reach(t)}>
        <CarriedIcon
          x={g.x + carry.dx}
          y={g.y + carry.dy}
          kind={kind}
          lift={lift}
          own={FAINT * (1 - there)}
          over={line ? 0 : there}
          free={line ? there : 0}
          name={tween(t, lift0, lift0 + LINE_FADE)}
          tilt={carry.tilt}
          // (At the line the window grows out of the outline, so that is gone at once.)
          opacity={tween(t, lift0, lift0 + LINE_FADE) * (line ? Number(t < onFrame(drop)) : 1 - tween(t, drop, drop + LINE_FADE))}
        />
      </Layer>,
    );
  };
  ghost("ghost-chat", "chat", SK.tabOff, SK.tabDrop, crossChat, chatCarry(t));
  ghost(
    "ghost-cal",
    "calendar",
    SK.iconOff,
    SK.dropIcon,
    crossR,
    iconCarry(t),
  );
  ghost("ghost-free", "calendar", SK.freeOff, SK.freeDrop, STACK_LINE, freeCarry(t), true);
  // Calendar out of its stack: it grows out of the outline in the hand into the window it was, stands free over both stacks with a shadow of
  // its own, and goes at once when its red button is clicked, a little smaller.
  const shutAt = SK.freeClose + ANSWER;
  if (t >= onFrame(SK.freeDrop) && t < shutAt + SHUT_FOR) {
    const p1 = spr(t, SK.freeDrop, SNAP);
    const from = { x: LINE_DROP.x - 29, y: LINE_DROP.y - (29 * FREE.h) / FREE.w, w: 58, h: (58 * FREE.h) / FREE.w };
    const shut = tween(t, shutAt, shutAt + SHUT_FOR, (x) => x ** 1.6);
    out.push(
      <Layer key="free-cal" z={ZS.carry + 2}>
        <Clip>
          <Win
            kind="calendar"
            rect={mixRect(from, FREE, p1)}
            z={20}
            focused
            scale={1 - 0.16 * shut}
            layout={{ w: WL.w, h: WL.h }}
            fit="scale"
            cast={freeShadow(tween(t, SK.freeDrop, SK.freeDrop + 5) * (1 - shut))}
          />
          <Lights shown={(1 - clamp(6 * shut)) * tween(t, SK.freeClose - 8, SK.freeClose - 5)} pressed={clamp(press)} />
        </Clip>
      </Layer>,
    );
  }
  // The pointer lies just above the bars, and just above what it carries: much higher, the close camera would show its tip beside
  // the button it is on.
  out.push(
    <Ptr
      key="ptr"
      x={p.x}
      y={p.y}
      zoom={zoom}
      z={7 + 18 * reach(t) + 26 * calCarry(t).lift}
      // (On the style button, at the right end of the bar, the arrow reaches past the display's edge.)
      within={p.x > DW - 60 ? { x: 0, y: -22, w: DW, h: DH + 22 } : undefined}
      clicks={[SK.toPill, SK.pick1, SK.freeClose, SK.pick2, SK.toBar]}
      pressed={press}
      opacity={ptrOpacity(t)}
    />,
  );
  return out;
}

/** The chapter's over pass as a component. */
export const StackOver: React.FC<{ t: number; zoom: number }> = ({
  t,
  zoom,
}) => <>{stackOver(t, zoom)}</>;

/** What lies in the screen's plane: the left stack, from LEFT_FLAT_AT (flat, as the Switch chapter draws it). */
export const stackUnder = (t: number, _zoom: number) =>
  t >= LEFT_FLAT_AT ? <>{leftStack(t)}</> : null;

/** For the sound pass and the film's root: the pointer's path. */
export const stackPointer = ptr;
