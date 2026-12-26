import React from "react";
import { getInputProps } from "remotion";
import { clamp, ease, envelope, mixRect, S, spr, sprIO, sprTo, tween, type SpringCfg } from "../lib/motion";
import { inset, type Rect } from "../lib/layout";
import { ACCENT } from "../theme";
import { pillStyleButton, tabBarStyleButton, tabBarTabCenter } from "../stage/StackBars";
import { DEEP } from "../stage/appglass";
import { CarriedIcon, LIFT_SPRING, LINE_FADE, LOOK_SPRING } from "../stage/TabLift";
import { APPS, type Kind } from "../stage/apps";
import { PALETTES, WINDOW_CORNER, WindowPlace } from "../explore/real/mac";
import { windowShadow } from "../explore/real/RealWindow";
import { SnapPulse } from "../studio/kit";
import { BAR_SPRING, StackBar, type BarTab } from "./bars";
import { project } from "./blur";
import { bezier, type ViewKey } from "./camera";
import { DESK_H } from "./desk";
import { carried, pointerPath, Ptr, type PressSpan, type PtrKey } from "./kit";
import { cutAt, ZS } from "./open";
import { ANSWER, Clip, NoShadow, over as lit, pillIcon, PILLS, WL, WR, ZL, ZR } from "./stack";
import { Layer, type View } from "./Stage3D";
import { Wallpaper } from "./wallpaper";
import { onFrame, Win } from "./win";
import { SCENE_DESK } from "./worlds";

// The landing page's Stack clip: how a stack comes to be, from an ordinary desktop on. It has a clock
// of its own, from 0; nothing of the film uses it.
//
// A. Two free windows on the wallpaper. No zones, no tabs.
// B. Reference is Shift-dragged to the left zone and fills it. C. Inbox to the right one, in the same rhythm.
// D. Calendar opens from the Dock and is Shift-dragged onto the left zone: the first stack. The tab bar comes, and both windows make room for it.
// E. More apps open, one after the other, and go on into their zones, as a window does that is sent there with ⌃⌥1 or ⌃⌥2; each adds its tab.
// F. Team chat's tab is dragged out of the right bar to the left zone. G. The bars become pills; Reference is picked in the left one; bars again.
// H. The desktop is swiped to the next one, on which two free windows lie: the first picture again.
//
// What the app does, and the clip therefore too (read in its code, 26 December 2026):
// - A zone with one window has no tab bar; the window fills the zone. With the second one the bar comes and the first makes room.
// - Tabs stand in the order the windows joined. The newest is in front.
// - A stack belongs to a display's zone, not to one of its desktops: snapped windows of two desktops share one bar. So the clip does not go from
//   few to many by changing the desktop. The bars are there only while one of their windows is on the screen: the next desktop, with free
//   windows only, has none.

const DW = 1440;
const DH = SCENE_DESK.h;
const SEAM = ZR.x;
/** The screen's menu bar is this much taller than the one the scenes are laid out under (Stage3D.tsx). */
const MENU = DESK_H - DH;

// ---------------------------------------------------------------- times (T = 1/30 s)

/** A window let go over a zone flies into it: there after SNAP_FOR, about 5 % past, and back (stack.tsx). */
const SNAP: SpringCfg = { w: 19, z: 0.7 };
const SNAP_FOR = (30 * (Math.PI - Math.acos(SNAP.z))) / (SNAP.w * Math.sqrt(1 - SNAP.z ** 2));
/** An app that opens and goes to its zone in one way: calmer, it is there after 13 T and hardly swings. */
const ARRIVE: SpringCfg = { w: 11.5, z: 0.86 };
const ARRIVE_FOR = (30 * (Math.PI - Math.acos(ARRIVE.z))) / (ARRIVE.w * Math.sqrt(1 - ARRIVE.z ** 2));

const DEAL0 = 206;
/**
 * The apps of E in the order they come, `after` the first one. The first goes to the stack one has just seen come to be, and has a little time to itself:
 * an app comes, a tab is added. The others follow on an even beat, each with a moment of rest before the next. Three things chose them: the left bar keeps to four tabs, whose names can be read;
 * no dark window and no wall of photographs, which flash between the white ones; and a quiet one last on each side, for they stay in front while the
 * eye is on the tab and the pill.
 */
const DEAL: { kind: Kind; left?: boolean; after: number }[] = [
  { kind: "browser", left: true, after: 0 },
  { kind: "assistant", after: 18 },
  { kind: "sheet", after: 35 },
  { kind: "chat", after: 52 },
  { kind: "notes", after: 69.5 },
];
const DEALT = DEAL0 + DEAL[DEAL.length - 1].after + ARRIVE_FOR;
const PRESS4 = Math.round(DEALT + 22);

export const K = {
  /** B: Reference. */
  grab1: 29,
  drop1: 50,
  lock1: 50 + SNAP_FOR,
  /** C: Inbox. */
  grab2: 84,
  drop2: 100,
  lock2: 100 + SNAP_FOR,
  /** D: Calendar. */
  open3: 116,
  grab3: 136,
  drop3: 161,
  lock3: 161 + SNAP_FOR,
  /** E. */
  deal: DEAL0,
  dealt: DEALT,
  /** F: Team chat's tab, in the film's own time. */
  tabPress: PRESS4,
  tabOff: PRESS4 + 2.6,
  tabLift: PRESS4 + 6.6,
  tabDrop: PRESS4 + 53 - SNAP_FOR,
  tabLock: PRESS4 + 53,
  /** G. */
  toPill: PRESS4 + 84,
  pick: PRESS4 + 124,
  toBar: PRESS4 + 151,
  /** H, once the camera is home. */
  swipe: PRESS4 + 180,
  swiped: PRESS4 + 206,
  end: PRESS4 + 212,
};

// ---------------------------------------------------------------- places

/** The two free windows. Their insides are laid out once at their zone's width and drawn smaller, so on the way into the zone nothing wraps anew. */
const PDF0: Rect = { x: 528, y: 172, w: 432, h: 620 };
const MAIL0: Rect = { x: 818, y: 318, w: 606, h: 466 };
const CAL0: Rect = { x: 840, y: 128, w: 480, h: 570 };
const GRIP1 = { x: PDF0.x + 222, y: PDF0.y + 20 };
const GRIP2 = { x: MAIL0.x + 316, y: MAIL0.y + 18 };
const GRIP3 = { x: CAL0.x + 214, y: CAL0.y + 15 };
const GO1 = { x: 330, y: 98 };
const GO2 = { x: 1010, y: 146 };
const GO3 = { x: GRIP3.x - CAL0.x + 38, y: GRIP3.y - 30 };

/**
 * A window under a tab bar: 30 pt lower than in the whole zone, and as tall, so that its foot lies under the screen's edge (which the clip never shows).
 * A window that makes room for the bar then slides, all of it and by fractions of a point. (Shorter by as much, as it is in the app, it is laid out anew
 * at every whole point: at the slow end of the way its content went on in steps.)
 */
const UL: Rect = { ...ZL, y: WL.y };
const UR: Rect = { ...ZR, y: WR.y };

const LEFT: Kind[] = ["pdf", "calendar", ...DEAL.filter((d) => d.left).map((d) => d.kind)];
const RIGHT: Kind[] = ["mail", ...DEAL.filter((d) => !d.left).map((d) => d.kind)];
const CHAT = RIGHT.indexOf("chat");
/** The left stack with the chat in it. */
const N_L = LEFT.length + 1;
const chatTab = tabBarTabCenter(ZR, RIGHT.length, CHAT);
const TAB_DROP = { x: 340, y: 384 };
const styleR = tabBarStyleButton(ZR);
/** What is picked in the left pill. (Not Reference: it would leave with this desktop and come with the next one, in one swipe.) */
const PICKED: Kind = "calendar";
const picked = LEFT.indexOf(PICKED);
const pickAt = pillIcon(ZL, N_L, picked, 1);
/** The last icon of the left pill while it is closed. */
const shutEnd = pillIcon(ZL, N_L, N_L - 1, 0);
const styleL = pillStyleButton(ZL, N_L);

// ---------------------------------------------------------------- the pointer

const KEYS: PtrKey[] = [
  [6, 1010, 560, true],
  [K.grab1 - 3, GRIP1.x, GRIP1.y, true],
  [K.grab1 + 2, GRIP1.x, GRIP1.y, true],
  [K.drop1 - 2, GO1.x, GO1.y, true],
  [K.lock1 + 2, GO1.x, GO1.y, true],
  [K.grab2 - 3, GRIP2.x, GRIP2.y, true],
  [K.grab2 + 2, GRIP2.x, GRIP2.y, true],
  [K.drop2 - 2, GO2.x, GO2.y, true],
  [K.open3 + 5, GO2.x, GO2.y, true],
  [K.grab3 - 3, GRIP3.x, GRIP3.y, true],
  [K.grab3 + 1.5, GRIP3.x, GRIP3.y, true],
  [K.drop3 - 2, GO3.x, GO3.y, true],
  [K.lock3 + 2, GO3.x, GO3.y, true],
  [K.lock3 + 20, 400, 560, true],
  [K.tabPress - 23, 1000, 430, true],
  [K.tabPress - 5, chatTab.x + 6, chatTab.y + 8, true],
  [K.tabPress + 2, chatTab.x + 6, chatTab.y + 8, true],
  [K.tabLift, chatTab.x - 10, chatTab.y + 28],
  [K.tabPress + 24, SEAM, 292],
  [K.tabDrop - 4, TAB_DROP.x, TAB_DROP.y, true],
  [K.tabLock, TAB_DROP.x, TAB_DROP.y, true],
  [K.toPill - 5, styleR.x, styleR.y + 1, true],
  [K.toPill + 4, styleR.x, styleR.y + 1, true],
  // (Under the right pill on the way over, not through it: it would open. To the left one's near end: there it does, and under the pointer.)
  [K.toPill + 17, 940, 122],
  [K.pick - 12, shutEnd.x + 2, shutEnd.y + 10],
  [K.pick - 5, pickAt.x + 9, pickAt.y + 7, true],
  [K.pick + 5, pickAt.x + 9, pickAt.y + 7, true],
  [K.toBar - 6, styleL.x, styleL.y + 1, true],
  [K.toBar + 5, styleL.x, styleL.y + 1, true],
  [K.toBar + 28, 600, 470, true],
];
const tap = (t: number): PressSpan => [t - 2, t + 1.5];
const PTR = pointerPath(KEYS, [
  [K.grab1 - 1, K.drop1],
  [K.grab2 - 1, K.drop2],
  [K.grab3 - 1, K.drop3],
  [K.tabPress - 1, K.tabDrop],
  tap(K.toPill),
  tap(K.pick),
  tap(K.toBar),
]);
const ptr = PTR.at;
/** For the still of the finished stacks: `--props '{"clip":"stack","bare":true}'` draws the clip without the pointer. */
const BARE = Boolean((getInputProps() as { bare?: boolean }).bare);
/** It is away while the apps of E come, and before the desktop is swiped. */
const ptrShown = (t: number) =>
  BARE ? 0 : Math.max(
    envelope(t, 7, K.lock3 + 9, 9, 10),
    envelope(t, K.tabPress - 20, K.toBar + 9, 6, 10),
  );

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.1) if (pred(t)) return t;
  return to;
}
const carry1 = carried(ptr, K.grab1, K.drop1);
const carry2 = carried(ptr, K.grab2, K.drop2);
const carry3 = carried(ptr, K.grab3, K.drop3);
const carryTab = carried(ptr, K.tabOff, K.tabDrop, { tilt: 0.5, maxTilt: 9 });
/** The zone a window is taken to lights as the pointer crosses into it, or, if it is there already, as the drag starts. */
const cross1 = when(K.grab1, K.drop1, (k) => ptr(k).x < SEAM);
const cross3 = when(K.grab3, K.drop3, (k) => ptr(k).x < SEAM);
/** (For a tab only 40 pt past the line: nearer to it the app would set the window free.) */
const crossTab = when(K.tabLift, K.tabDrop, (k) => ptr(k).x < SEAM - 40);
/** The left pill opens as the pointer comes to it: 7 pt from its edge, as in the app (WindowLayout.swift, `hoverBounds`). */
const touchPill = when(K.toPill + 17, K.pick, (k) => ptr(k).x < shutEnd.x + 18 + 7 && ptr(k).y < shutEnd.y + 16 + 7);

// ---------------------------------------------------------------- state over time

const LIVELY: SpringCfg = { w: 17, z: 0.72 };
const comeOf = (kind: Kind) => DEAL0 + DEAL.find((d) => d.kind === kind)!.after;
/** When a dealt window's tab opens: as it comes near its zone. And when an app that opens is seen to be there, and takes the focus. */
const TAB_AT = 7;
const SEEN = 5;
/** How far each side's tab bar is there. */
const barL = (t: number) => spr(t, K.drop3 + 1.5, LIVELY);
const barR = (t: number) => spr(t, DEAL0 + DEAL.find((d) => !d.left)!.after + TAB_AT, LIVELY);
/** 0 tab bar, 1 pill. */
const styleAt = (t: number) => (t < K.toBar + ANSWER ? spr(t, K.toPill + ANSWER, BAR_SPRING.style) : 1 - spr(t, K.toBar + ANSWER, BAR_SPRING.style));

type Joined = { kind: Kind; at: number };
const IN_LEFT: Joined[] = [{ kind: "pdf", at: -100 }, { kind: "calendar", at: K.drop3 }, ...DEAL.filter((d) => d.left).map((d) => ({ kind: d.kind, at: comeOf(d.kind) + TAB_AT })), { kind: "chat", at: K.tabDrop }];
const IN_RIGHT: Joined[] = [{ kind: "mail", at: -100 }, ...DEAL.filter((d) => !d.left).map((d) => ({ kind: d.kind, at: comeOf(d.kind) + TAB_AT }))];

function tabsOf(t: number, joined: Joined[], gone?: { kind: Kind; at: number }): BarTab[] {
  const left = gone && t >= gone.at ? 1 - spr(t, gone.at, BAR_SPRING.join) : 1;
  return joined
    .filter((j) => t >= j.at)
    .map((j) => ({ kind: j.kind, weight: j.kind === gone?.kind ? left : clamp(spr(t, j.at, BAR_SPRING.join)) }))
    .filter((q) => q.weight > 0.002);
}

/**
 * For how many tabs the names in each bar are shortened, from the first tab to the last (bars.tsx, `fitCount`): they never change their length then. On the
 * left there is room for "Reference.pdf" among four, in the bar and in the pill alike; on the right no name needs to be cut.
 */
const FIT = { left: 3.4, right: RIGHT.length };
/** The mark of the chosen tab goes there as the tab opens, a little ahead of it. */
const MARK: SpringCfg = { w: 26, z: 0.9 };

/** The app named in the menu bar: the front window's. */
export function stackClipApp(t: number): string {
  let k: Kind = t < onFrame(K.grab2) ? "pdf" : t < onFrame(K.open3 + SEEN) ? "mail" : "calendar";
  for (const d of DEAL) if (t >= onFrame(DEAL0 + d.after + SEEN)) k = d.kind;
  if (t >= onFrame(K.tabDrop)) k = "chat";
  if (t >= onFrame(K.pick)) k = PICKED;
  // (On the next desktop Reference is in front.)
  if (t >= onFrame((K.swipe + K.swiped) / 2 - 3)) k = "pdf";
  return APPS[k].app;
}

// ---------------------------------------------------------------- camera

const HOME: Partial<View> = { x: 748, y: 448, zoom: 0.93, rx: 0.9, ry: -1.8, sx: 960, sy: 636 };
/** On the left zone's tab bar. */
const BIRTH: Partial<View> = { x: 392, y: 214, zoom: 1.44, rx: 3.2, ry: 3, sx: 900, sy: 502 };
export const STACK_CLIP_VIEW: ViewKey[] = [
  [0, HOME],
  [K.grab1 - 4, HOME],
  [K.lock1 + 8, { x: 672, y: 446, zoom: 0.94, rx: 1.3, ry: 3, sx: 960, sy: 640 }],
  [K.lock2 + 8, { x: 776, y: 444, zoom: 0.945, rx: 1.1, ry: -2.8 }],
  [K.grab3 + 3, { x: 752, y: 446, zoom: 0.94, rx: 1, ry: -2, sx: 960, sy: 640 }],
  // In close as the first tab bar comes, and there while one reads its two names; then all the way back for the apps that follow.
  [K.lock3 + 9, BIRTH],
  [K.lock3 + 20, BIRTH],
  [K.deal + 20, { x: 728, y: 450, zoom: 0.92, rx: 0.8, ry: 0.6, sx: 960, sy: 636 }],
  [K.dealt + 2, { x: 740, y: 450, zoom: 0.92, rx: 0.9, ry: -1.8 }],
  [K.tabPress, { x: 768, y: 446, zoom: 0.94, rx: 1, ry: -2.5 }],
  [K.tabLock, { x: 690, y: 444, zoom: 0.94, rx: 1.1, ry: 1.6 }],
  [K.toPill + 6, PILLS],
  [K.toBar + 3, PILLS],
  [K.swipe + 4, HOME],
];

/** The film's lens, on the left pill while a window is picked in it (clips.tsx, `clipFocus`). */
export const STACK_CLIP_LENS = { from: K.toPill + 12, to: K.toBar - 4, at: [288, 104] as const, r: [470, 200] as const };

// ---------------------------------------------------------------- drawing

/**
 * A lit zone's fill (%), the same for all four drags. The app's own setting for it goes from 5 to 40 and is 14 to begin with, which was hardly to be seen on
 * the bare wallpaper of the first two. (Its name in the middle, another setting, is off: a window in the hand would hide half of it.)
 */
const FILL = 26;
const Zone: React.FC<{ t: number; rect: Rect; on: number; off: number }> = ({ t, rect, on, off }) => {
  const o = envelope(t, on, off, 6, 5, ease.outCubic, ease.inOutCubic);
  if (o <= 0.001) return null;
  const k = 0.965 + 0.035 * clamp(spr(t, on, S.ui), 0, 1.04);
  const r = inset(rect, 4);
  return <div style={{ position: "absolute", left: r.x, top: r.y, width: r.w, height: r.h, borderRadius: 14, opacity: o, scale: String(k), background: `color-mix(in srgb, ${ACCENT} ${FILL}%, transparent)`, boxShadow: `inset 0 0 0 3px ${ACCENT}` }} />;
};

/** The shadow of a window under way to its zone: it closes under it as it lies down there, where none is drawn. */
const inFlight = (k: number) => `0 0 0 0.5px rgba(0,0,0,${(0.08 + 0.14 * k).toFixed(4)}), 0 18px 48px rgba(0,0,0,${(0.26 * k).toFixed(4)}), 0 5px 14px rgba(0,0,0,${(0.14 * k).toFixed(4)})`;

/** What the desktop lends a window's sidebar or toolbar (mac.tsx, `DeskGlass`), for one that is drawn smaller than it is laid out: from its middle, and never past the picture's foot. */
const Glassed: React.FC<{ r: Rect; to: Rect; children: React.ReactNode }> = ({ r, to, children }) => {
  const high = (r.h * to.w) / r.w;
  const x = r.x + (r.w - to.w) / 2, y = clamp(MENU + r.y + (r.h - high) / 2, 0, Math.max(0, DESK_H - high));
  return <WindowPlace.Provider value={{ x, y }}>{children}</WindowPlace.Provider>;
};
const HAIR = (k: number) => `0 0 0 ${(0.75 / k).toFixed(3)}px rgba(8,14,32,0.2)`;
/** The inside and the edge of a window whose frame on the desk is `r`: laid out once at its size in its zone (`to`), so that on the way there nothing wraps anew. */
const Body: React.FC<{ kind: Kind; r: Rect; to: Rect; focused: boolean }> = ({ kind, r, to, focused }) => (
  <Glassed r={r} to={to}>
    <Win kind={kind} rect={{ x: 0, y: 0, w: to.w, h: (r.h * to.w) / r.w }} z={1} focused={focused} glide={false} layout={{ w: to.w, h: to.h }} cast={HAIR(r.w / to.w)} />
  </Glassed>
);
const Shade: React.FC<{ r: Rect; to: Rect; cast: string; turn?: string }> = ({ r, to, cast, turn = "" }) => (
  <div style={{ position: "absolute", left: 0, top: 0, width: Math.round(r.w), height: Math.round(r.h), transformOrigin: "0 0", transform: `${turn}translate(${r.x}px, ${r.y}px)`, borderRadius: (WINDOW_CORNER * r.w) / to.w, boxShadow: cast }} />
);

/** A free window at rest, in the screen's plane. */
const Free: React.FC<{ kind: Kind; r: Rect; to: Rect; focused?: boolean }> = ({ kind, r, to, focused = false }) => (
  <>
    <Shade r={r} to={to} cast={windowShadow(PALETTES.light, focused)} />
    <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, transformOrigin: "0 0", transform: `translate(${r.x}px, ${r.y}px) scale(${r.w / to.w})` }}>
      <Body kind={kind} r={r} to={to} focused={focused} />
    </div>
  </>
);
const FreeMail: React.FC = () => <Free kind="mail" r={MAIL0} to={ZR} />;
const FreePdf: React.FC = () => <Free kind="pdf" r={PDF0} to={ZL} focused />;

/**
 * A window under way: its layer carries the movement, in the browser's compositor, so it goes by fractions of a pixel. (Moved by a transform inside its
 * layer, as the film's windows are, its content is put on whole points: at the slow end of a way it went on every other frame, by a point.)
 * What the screen's edge has to cut off, its shadow, lies in a layer of its own.
 */
function moving(key: string, o: { kind: Kind; r: Rect; to: Rect; z: number; focused: boolean; cast: string; turn?: { x: number; y: number; deg: number }; landing?: boolean }): React.ReactElement[] {
  const turn = o.turn && Math.abs(o.turn.deg) > 1e-4 ? `translate(${o.turn.x}px, ${o.turn.y}px) rotate(${o.turn.deg}deg) translate(${-o.turn.x}px, ${-o.turn.y}px) ` : "";
  return [
    <Layer key={`${key}-shade`} z={o.z}>
      <Clip>
        <Shade r={o.r} to={o.to} cast={o.cast} turn={turn} />
      </Clip>
    </Layer>,
    <Layer key={key} z={o.z} style={{ transform: `translate3d(0px, 0px, ${o.z + 0.005}px) ${turn}translate(${o.r.x}px, ${o.r.y}px) scale(${o.r.w / o.to.w})` }}>
      <div style={{ position: "absolute", left: 0, top: 0, width: o.to.w, height: (o.r.h * o.to.w) / o.r.w, clipPath: o.landing ? past(o.r, o.to) : undefined }}>
        <Body kind={o.kind} r={o.r} to={o.to} focused={o.focused} />
      </div>
    </Layer>,
  ];
}
/**
 * A window swings a little past its place and back, as the film's do. What is beyond the screen's edge then, or above its zone, is cut off, in the window's own
 * points. (Held at those edges instead, it stopped dead on the frame it got there.)
 */
const past = (r: Rect, to: Rect): string | undefined => {
  const over = [to.y - r.y, r.x + r.w - DW, -1, -r.x].map((v) => (v > 0 ? `${((v * to.w) / r.w).toFixed(3)}px` : "-20px"));
  return over.some((v) => v !== "-20px") ? `inset(${over.join(" ")})` : undefined;
};
const scaled = (r: Rect, k: number): Rect => ({ x: r.x + (r.w * (1 - k)) / 2, y: r.y + (r.h * (1 - k)) / 2, w: r.w * k, h: r.h * k });

type Hand = { kind: Kind; rest: Rect; to: Rect; grab: number; drop: number; lock: number; carry: ReturnType<typeof carried>; /** It opens from the Dock at this time. */ open?: number };
const HANDS: Hand[] = [
  { kind: "pdf", rest: PDF0, to: ZL, grab: K.grab1, drop: K.drop1, lock: K.lock1, carry: carry1 },
  { kind: "mail", rest: MAIL0, to: ZR, grab: K.grab2, drop: K.drop2, lock: K.lock2, carry: carry2 },
  { kind: "calendar", rest: CAL0, to: UL, grab: K.grab3, drop: K.drop3, lock: K.lock3, carry: carry3, open: K.open3 },
];
/** How long after it is let go a window is still drawn by the hand's layer. */
const SETTLED = 22;

/** Where an app starts from: small, at the Dock, under the picture's lower edge. */
function dockOf(to: Rect): Rect {
  const w = 0.36 * to.w, h = 0.36 * to.h;
  const cx = 720 + 0.3 * (to.x + to.w / 2 - 720);
  return { x: cx - w / 2, y: DH + 14, w, h };
}
/** The spring an app rises on to a place of its own. */
const RISE: SpringCfg = { w: 12, z: 0.78 };
/** A window that is carried by its title bar with weight, and snaps into its zone (the film's Calendar, stack.tsx). */
function inHand(t: number, h: Hand): React.ReactElement[] {
  const born = h.open === undefined ? h.grab : cutAt(h.open);
  if (t < born || t >= h.drop + SETTLED) return [];
  const p = ptr(Math.min(t, h.drop + 4));
  const c = h.carry(t);
  // (Opened from the Dock it rises from under the picture's lower edge to its place, as the apps of E do; until then it is nowhere to be seen.)
  const rest = h.open === undefined ? h.rest : mixRect(dockOf(h.rest), h.rest, spr(t, h.open, RISE));
  // It hangs behind a quick hand, but never so far that the pointer leaves the title bar it holds.
  const grip = ptr(h.grab).y, hand = p.y - grip, behind = c.dy - hand, room = grip - h.rest.y - 6;
  const at = { ...rest, x: rest.x + c.dx, y: rest.y + hand + (behind > 0 ? room * Math.tanh(behind / room) : behind) };
  const snap = t < h.drop ? 0 : spr(t, h.drop, SNAP);
  const r = scaled(mixRect(at, h.to, snap), 1 + 0.024 * c.lift);
  const l = c.lift;
  // Picked up: a deeper shadow and a close, dark one along its edge. A window that lands beside another one lets its shadow go; the first one, on the bare wallpaper, keeps it.
  const cast = [
    windowShadow(PALETTES.light, focusedKind(t) === h.kind, l, h.kind === "pdf" ? 1 : 1 - tween(t, h.lock - 1, h.lock + 11, ease.inOutCubic)),
    ...(l > 0.01 ? [`0 ${2 + 2 * l}px ${6 + 4 * l}px rgba(0,0,0,${(0.24 * l).toFixed(3)})`, `0 ${18 + 22 * l}px ${40 + 40 * l}px rgba(0,0,0,${(0.26 * l).toFixed(3)})`, `0 ${6 + 6 * l}px ${16 + 12 * l}px rgba(0,0,0,${(0.2 * l).toFixed(3)})`] : []),
  ].join(", ");
  // It rises out of the screen's plane, and is down at its stack's height before the stack's own layer takes over.
  const seat = (h.to.x === 0 ? ZS.left : ZS.right) + 0.05;
  const z = 26 * l + (t < h.drop ? (h.open === undefined ? 0.7 + (ZS.carry - 0.7) * clamp(3 * l) : ZS.carry) : ZS.carry + (seat - ZS.carry) * tween(t, h.drop + 4, h.drop + SETTLED - 2));
  return moving(`hand-${h.kind}`, { kind: h.kind, r, to: h.to, landing: t >= h.drop, z, focused: focusedKind(t) === h.kind, cast, turn: { x: p.x, y: p.y, deg: c.tilt * (1 - tween(t, h.drop - 10, h.drop - 2)) } });
}

/** It is drawn as a seated window this long after it set out. */
const LAID = 26;
function dealt(t: number, i: number): React.ReactElement[] {
  const d = DEAL[i], at = DEAL0 + d.after;
  if (t < at || t >= at + LAID) return [];
  const to = d.left ? UL : UR;
  const r = mixRect(dockOf(to), to, spr(t, at, ARRIVE));
  const seat = (d.left ? ZS.left : ZS.right) + 0.05;
  return moving(`deal-${d.kind}`, {
    kind: d.kind,
    r,
    to,
    landing: true,
    // Over everything on its way, and down among its own stack once it lies there.
    z: seat + 0.02 * i + (ZS.right + 0.2 + 0.03 * i - seat) * (1 - tween(t, at + ARRIVE_FOR, at + LAID - 1)),
    focused: focusedKind(t) === d.kind,
    cast: inFlight(1 - tween(t, at + ARRIVE_FOR - 5, at + ARRIVE_FOR + 5)),
  });
}

/** The window that lies in front in a zone, of those that have settled there. */
function seated(t: number, side: "L" | "R"): { kind: Kind; at: number } | null {
  const all: { kind: Kind; at: number }[] =
    side === "L"
      ? [{ kind: "pdf", at: K.drop1 + SETTLED }, { kind: "calendar", at: K.drop3 + SETTLED }, ...DEAL.filter((d) => d.left).map((d) => ({ kind: d.kind, at: DEAL0 + d.after + LAID })), { kind: "chat", at: K.tabDrop + 24 }, { kind: PICKED, at: onFrame(K.pick) }]
      : [{ kind: "mail", at: K.drop2 + SETTLED }, ...DEAL.filter((d) => !d.left).map((d) => ({ kind: d.kind, at: DEAL0 + d.after + LAID }))];
  return all.filter((w) => t >= w.at).pop() ?? null;
}
const focusedKind = (t: number): Kind => {
  let k: Kind = t < K.grab2 ? "pdf" : t < onFrame(K.open3 + SEEN) ? "mail" : "calendar";
  for (const d of DEAL) if (t >= onFrame(DEAL0 + d.after + SEEN)) k = d.kind;
  if (t >= K.tabDrop) k = "chat";
  if (t >= onFrame(K.pick)) k = PICKED;
  return k;
};

/** A tab bar that comes with a zone's second window: it opens downwards from the menu bar as the windows make room. */
const Born: React.FC<{ zone: Rect; grown: number; children: React.ReactNode }> = ({ zone, grown, children }) => (
  <div style={{ ...DEEP, position: "absolute", left: 0, top: 0, width: 0, height: 0, scale: `1 ${grown}`, transformOrigin: `0px ${zone.y}px` }}>{children}</div>
);

/** The stacks, their front windows and their bars. `flat` 1..0: how far they stand off the screen (0: in its plane, before the desktop is swiped). */
function stacks(t: number, flat: number): React.ReactElement[] {
  const out: React.ReactElement[] = [];
  const pc = styleAt(t);
  const bl = barL(t), br = barR(t);
  const wl = mixRect(ZL, UL, clamp(bl, 0, 1.06) * (1 - pc)), wr = mixRect(ZR, UR, clamp(br, 0, 1.06) * (1 - pc));
  const L = seated(t, "L"), R = seated(t, "R");
  const front = focusedKind(t);
  const pop = (at: number) => 0.985 + 0.015 * clamp(spr(t, at, S.ui), 0, 1.02);
  const pickedAt = onFrame(K.pick);
  const press = PTR.press(t);
  // (The one that was in front stays under a window that is picked, while that one comes to its full size.)
  if (t >= pickedAt && t < pickedAt + 8)
    out.push(
      <Layer key="was-L" z={ZS.left * flat - 0.1}>
        <Clip>
          <Win key="win-was" kind="chat" rect={ZL} z={10} square={clamp(bl) * (1 - pc)} glide={false} focused={false} />
        </Clip>
      </Layer>,
    );
  if (L) {
    const k = t >= pickedAt ? pop(pickedAt) : 1, cx = ZL.x + ZL.w / 2, cy = ZL.y + ZL.h / 2;
    out.push(
      <Layer key="front-L" z={ZS.left * flat} style={{ transform: `translate3d(${((1 - k) * cx).toFixed(4)}px, ${(wl.y - ZL.y + (1 - k) * cy).toFixed(4)}px, ${ZS.left * flat}px) scale(${k})` }}>
        <Clip>
          <Win key={`win-${L.kind}`} kind={L.kind} rect={ZL} z={10} square={clamp(bl) * (1 - pc)} glide={false} focused={front === L.kind} />
        </Clip>
      </Layer>,
    );
  }
  if (R)
    out.push(
      <Layer key="front-R" z={ZS.right * flat + 0.01} style={{ transform: `translate3d(0px, ${(wr.y - ZR.y).toFixed(4)}px, ${ZS.right * flat + 0.01}px)` }}>
        <NoShadow>
          <Clip>
            <Win key={`win-${R.kind}`} kind={R.kind} rect={ZR} z={10} square={clamp(br) * (1 - pc)} glide={false} focused={front === R.kind} />
          </Clip>
        </NoShadow>
      </Layer>,
    );
  if (bl > 0.001) {
    const tabs = tabsOf(t, IN_LEFT);
    const moves: [number, number][] = [[0, 0], [K.drop3, 1], ...DEAL.filter((d) => d.left).map((d, i): [number, number] => [DEAL0 + d.after + TAB_AT, 2 + i]), [K.tabDrop, N_L - 1], [K.pick, picked]];
    out.push(
      <Layer key="bar-L" z={ZS.barL * flat + 0.02}>
        <Born zone={ZL} grown={bl}>
          <StackBar
            zone={ZL}
            tabs={tabs}
            selected={Math.min(tabs.length - 1, sprTo(t, moves, MARK))}
            style={pc}
            expansion={sprIO(t, touchPill, K.end, BAR_SPRING.open, BAR_SPRING.close)}
            fitCount={FIT.left}
            opacity={clamp(bl * 2.5)}
            z={12}
            hover={t >= K.pick - 7 && t < K.pick + 8 ? picked : null}
            hoverShow={lit(t, K.pick - 7, K.pick + 3)}
            styleHover={lit(t, K.toBar - 8, K.toBar + 4)}
            pressed={t >= K.pick - 2.5 && t < K.pick + 8 ? { index: picked, amount: clamp(press) } : null}
          />
        </Born>
      </Layer>,
    );
  }
  if (br > 0.001) {
    const tabs = tabsOf(t, IN_RIGHT, { kind: "chat", at: K.tabDrop });
    const moves: [number, number][] = [[0, 0], ...DEAL.filter((d) => !d.left).map((d, i): [number, number] => [DEAL0 + d.after + TAB_AT, 1 + i])];
    // (Once the chat has closed, the window in front is one place further to the left.)
    const here = tabs.findIndex((q) => q.kind === RIGHT[RIGHT.length - 1]);
    const gone = t >= K.tabDrop ? spr(t, K.tabDrop, BAR_SPRING.join) : 0;
    const selected = t < K.tabDrop ? sprTo(t, moves, MARK) : here;
    const lifted = t >= K.tabOff && gone < 0.99 ? tabs.findIndex((q) => q.kind === "chat") : -1;
    out.push(
      <Layer key="bar-R" z={ZS.barR * flat + 0.03}>
        <Born zone={ZR} grown={br}>
          <StackBar
            zone={ZR}
            tabs={tabs}
            selected={Math.min(tabs.length - 1, selected)}
            style={pc}
            expansion={0}
            fitCount={FIT.right}
            opacity={clamp(br * 2.5)}
            z={14}
            hover={t >= K.tabPress - 8 && t < K.tabLift + 5 ? CHAT : null}
            hoverShow={lit(t, K.tabPress - 8, K.tabLift)}
            closeOpacity={lit(t, K.tabPress - 8, K.tabLift - 3)}
            lifted={lifted >= 0 ? lifted : null}
            styleHover={lit(t, K.toPill - 8, K.toPill + 4)}
            pressed={t >= K.tabPress - 0.5 && t < K.tabLift + 3 ? { index: CHAT, amount: clamp(press) } : null}
          />
        </Born>
      </Layer>,
    );
  }
  return out;
}

/** The desktop is swiped as macOS does it: this one and the next side by side, a narrow black bar between them; the menu bar stays. */
const GAP = 24;
const SWIPE = bezier(0.32, 0, 0.1, 1);
/** From here on the stacks lie in the screen's plane, whose edges cut them off as they leave. */
const FLAT = cutAt(K.swipe);
const Desktop: React.FC<{ x: number; children: React.ReactNode }> = ({ x, children }) => (
  <div style={{ position: "absolute", left: 0, top: -MENU, width: DW, height: DESK_H, transform: `translateX(${x.toFixed(3)}px)` }}>
    <Wallpaper screen="macbook" />
    <div style={{ position: "absolute", left: 0, top: MENU, width: 0, height: 0 }}>{children}</div>
  </div>
);

/** What lies in the screen's plane: the free windows until they are taken, and both desktops while one is swiped to the other. */
export function stackClipUnder(t: number): React.ReactNode {
  if (t < FLAT)
    return (
      <>
        {t < K.grab2 && <FreeMail />}
        {t < K.grab1 && <FreePdf />}
      </>
    );
  const p = SWIPE((t - K.swipe) / (K.swiped - K.swipe));
  if (p >= 1)
    return (
      <>
        <FreeMail />
        <FreePdf />
      </>
    );
  return (
    <>
      <div style={{ position: "absolute", left: 0, top: -MENU, width: DW, height: DESK_H, background: "#000" }} />
      <Desktop x={-p * (DW + GAP)}>{stacks(t, 0)}</Desktop>
      <Desktop x={(1 - p) * (DW + GAP)}>
        <FreeMail />
        <FreePdf />
      </Desktop>
    </>
  );
}

const reach = (t: number) => clamp(sprIO(t, K.tabLift, K.tabDrop, S.ui, S.soft));

/** What stands above the screen: the window in the hand, the stacks, the zones, the carried tab, the pointer. */
export function stackClipOver(t: number, zoom: number): React.ReactElement[] {
  const p = ptr(t);
  const out: React.ReactElement[] = [];
  if (t < FLAT) out.push(...stacks(t, 1 - tween(t, K.toBar + 8, K.swipe - 1)));
  DEAL.forEach((_, i) => out.push(...dealt(t, i)));
  out.push(
    <Layer key="zones" z={ZS.zones}>
      <Zone t={t} rect={ZL} on={cross1} off={K.drop1} />
      <Zone t={t} rect={ZR} on={K.grab2 + 4} off={K.drop2} />
      <Zone t={t} rect={ZL} on={cross3} off={K.drop3} />
      <Zone t={t} rect={ZL} on={crossTab} off={K.tabDrop} />
      <div style={{ position: "absolute", left: 0, top: 0, width: DW, height: DH, overflow: "hidden", borderRadius: 12, zIndex: 2600 }}>
        <SnapPulse t={t} at={K.lock1} rect={ZL} radius={WINDOW_CORNER} />
        <SnapPulse t={t} at={K.lock2} rect={ZR} radius={WINDOW_CORNER} />
        <SnapPulse t={t} at={K.lock3} rect={WL} radius={WINDOW_CORNER} />
        <SnapPulse t={t} at={K.tabLock} rect={WL} radius={WINDOW_CORNER} />
      </div>
    </Layer>,
  );
  for (const h of HANDS) out.push(...inHand(t, h));
  // The chat grows out of its dropped tab into the left zone.
  if (t >= onFrame(K.tabDrop) && t < K.tabDrop + 24) {
    const q = spr(t, K.tabDrop, SNAP);
    const from = ptr(K.tabDrop), w0 = 64, h0 = (w0 * UL.h) / UL.w;
    const shade = tween(t, K.tabDrop, K.tabDrop + 5.5) * (1 - tween(t, K.tabLock, K.tabLock + 11.5));
    const r = mixRect({ x: from.x - w0 / 2, y: from.y - 6 - h0 / 2, w: w0, h: h0 }, UL, q);
    out.push(...moving("grown-chat", { kind: "chat", r, to: UL, landing: true, z: ZS.left + 0.05 + (ZS.zones + 0.3 - ZS.left) * (1 - tween(t, K.tabLock + 2, K.tabDrop + 23)), focused: true, cast: inFlight(shade) }));
  }
  if (t >= K.tabOff && t < K.tabDrop + 8) {
    const c = carryTab(t), g = ptr(K.tabOff);
    const there = spr(t, crossTab, LOOK_SPRING);
    out.push(
      <Layer key="ghost-chat" z={0} style={{ transform: `translate3d(${g.x + c.dx}px, ${g.y + c.dy}px, ${ZS.ghost + 18 * reach(t)}px)` }}>
        <CarriedIcon x={0} y={0} kind="chat" lift={spr(t, K.tabOff, LIFT_SPRING)} own={0.45 * (1 - there)} over={there} name={tween(t, K.tabOff, K.tabOff + LINE_FADE)} tilt={c.tilt} opacity={tween(t, K.tabOff, K.tabOff + LINE_FADE) * (1 - tween(t, K.tabDrop, K.tabDrop + LINE_FADE))} />
      </Layer>,
    );
  }
  const lift = Math.max(...HANDS.map((h) => h.carry(t).lift));
  out.push(
    <Layer key="ptr" z={0} style={{ transform: `translate3d(${p.x}px, ${p.y}px, 0px)` }}>
      <Ptr
        x={0}
        y={0}
        zoom={zoom}
        z={7 + 18 * reach(t) + 26 * lift}
        within={p.x > 1380 ? { x: -p.x, y: -22 - p.y, w: DW, h: DH + 22 } : undefined}
        clicks={[K.toPill, K.pick, K.toBar]}
        pressed={PTR.press(t)}
        opacity={ptrShown(t)}
      />
    </Layer>,
  );
  return out;
}

/** The lens at time t (clips.tsx, `clipFocus`), given the clip's view. */
export function stackClipLens(t: number, view: View, top: number) {
  const smooth = (u: number) => { const k = clamp(u); return k * k * k * (k * (6 * k - 15) + 10); };
  const { from, to, at, r } = STACK_CLIP_LENS;
  const k = Math.min(smooth((t - from) / 18), 1 - smooth((t - to) / 12));
  if (k * 2 < 0.06) return null;
  const c = project(view, at[0], at[1]);
  return { soft: k * 2, c: [c.x, c.y - top], r: [...r], reach: 1.5, chips: [], band: false };
}
