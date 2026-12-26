import React from "react";
import { clamp, ease, envelope, glide2, mixRect, press, S, spr, sprIO, tween, type K2, type Rect } from "../lib/motion";
import { Window } from "../stage/Window";
import { Pill, TabBar, pillStyleButton, pillTabCenter, tabBarStyleButton, tabBarTabCenter } from "../stage/StackBars";
import { Ghost, ZoneHighlight } from "../stage/Overlays";
import type { Kind } from "../stage/apps";
import { carry, highlight } from "../promo/kit";
import { depth, Layer } from "./space";
import { Ptr, SnapPulse, type HintItem } from "./kit";
import { LEFT, RIGHT, WL, WR, ZL, ZR } from "./desk";
import { T } from "./timeline";

// 0:08–0:20 — Stack (bars 5–10): how the windows got there. A window that has just opened is
// Shift-dragged onto the right zone and joins its stack; a tab is dragged to the other zone; the
// style button turns the tab bars into pills, an app is clicked in the pill, and the button turns
// them back.

const s = T.stack;
const CAL0: Rect = { x: 110, y: 190, w: 610, h: 460 };
const R7: Kind[] = [...RIGHT, "calendar"];
/** Right stack once the chat window has left. */
export const RIGHT2: Kind[] = ["mail", "notes", "sheet", "terminal", "gallery", "calendar"];
/** Left stack once it has joined. */
export const LEFT2: Kind[] = [...LEFT, "chat"];

const chatTab = tabBarTabCenter(ZR, 7, 3);
const barStyle = tabBarStyleButton(ZR);
const pillStyle = pillStyleButton(ZR, 6);
/** The app clicked in the pill (Photos), which stays in front for the Switch chapter. */
export const PICK = 4;
const pickTab = pillTabCenter(ZR, 6, PICK, 1);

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

const PTR: K2[] = [
  [s + 34, 1150, 770],
  [s + 54, 420, 206, true],
  [s + 62, 420, 206, true],
  [s + 84, 800, 250],
  [s + 100, 1010, 300, true],
  [s + 108, 1010, 300, true],
  [s + 128, 1090, 190],
  [s + 144, chatTab.x + 6, chatTab.y + 9, true],
  [s + 158, chatTab.x + 6, chatTab.y + 9, true],
  [s + 176, 690, 250],
  [s + 190, 300, 420, true],
  [s + 199, 300, 420, true],
  [s + 216, 920, 300],
  [s + 234, barStyle.x, barStyle.y + 3, true],
  [s + 244, barStyle.x, barStyle.y + 3, true],
  [s + 262, pickTab.x + 4, pickTab.y + 5, true],
  [s + 276, pickTab.x + 4, pickTab.y + 5, true],
  [s + 306, pillStyle.x, pillStyle.y + 3, true],
  [s + 320, pillStyle.x, pillStyle.y + 3, true],
  [s + 340, 1180, 430, true],
];
const ptr = (t: number) => glide2(t, PTR);

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.5) if (pred(t)) return t;
  return to;
}
const crossIn = when(SK.grab, SK.drop, (k) => ptr(k).x > ZR.x);
const crossOut = when(SK.tabLift, SK.tabDrop, (k) => ptr(k).x < ZR.x);

export const stackApp = (t: number) => (t < SK.open ? "Mail" : t < SK.tabDrop ? "Calendar" : t < SK.pick ? "Chat" : "Gallery");

export const STACK_HINTS: HintItem[] = [
  { at: s + 44, out: s + 114, keys: ["⇧"], label: "Hold Shift. Drop it on a zone.", presses: [SK.grab] },
  { at: s + 126, out: s + 216, label: "Drag a tab to another zone." },
  { at: s + 228, out: s + 338, label: "Pill or tab bar. One click." },
];

const Zone: React.FC<{ t: number; rect: Rect; on: number; off: number; label: string }> = ({ t, rect, on, off, label }) => {
  const h = highlight(t, on, off);
  if (h.opacity <= 0.001) return null;
  return (
    <div style={{ position: "absolute", left: 0, top: 0, scale: String(h.scale), transformOrigin: `${rect.x + rect.w / 2}px ${rect.y + rect.h / 2}px` }}>
      <ZoneHighlight rect={rect} opacity={h.opacity} label={label} />
    </div>
  );
};

export const StackScene: React.FC<{ t: number; zoom: number }> = ({ t, zoom }) => {
  const p = ptr(t);
  const open = spr(t, SK.open, S.ui);
  const cal = carry(t, CAL0, ptr, SK.grab, SK.drop, WR);
  const joined = t >= SK.drop;
  const settle = spr(t, SK.drop, S.snap);
  const moved = t >= SK.tabDrop;
  const mj = spr(t, SK.tabDrop, S.soft);
  // 0 tab bar, 1 pill.
  const pill = t < SK.toBar ? spr(t, SK.toPill + 1, S.ui) : 1 - spr(t, SK.toBar + 1, S.ui);
  const pc = clamp(pill);
  const wl = mixRect(WL, ZL, pc);
  const wr = mixRect(WR, ZR, pc);
  const square = pc < 0.5;
  const bars = 1 - clamp(pill * 1.7);
  const pills = clamp(pill * 1.5 - 0.25);
  const expansion = sprIO(t, SK.near, SK.toBar + 3, S.ui, S.ui);
  const lift = t >= SK.tabLift && t < SK.tabDrop ? spr(t, SK.tabLift, S.ui) : 0;
  const picked = spr(t, SK.pick + 1, S.ui);
  const hoverTab = t >= SK.tabPress - 10 && t < SK.tabLift ? 3 : null;
  return (
    <>
      <Layer z={depth(1, 0)}>
        {(!moved || mj < 0.999) && <Window kind="pdf" rect={wl} z={10} squareTop={square} />}
        {moved && <Window kind="chat" rect={wl} z={11} squareTop={square} opacity={clamp(mj * 1.6)} scale={0.975 + 0.025 * mj} focused={t < SK.toPill} />}
      </Layer>
      <Layer z={depth(2, 0)}>
        {(!joined || settle < 0.999) && <Window kind="mail" rect={WR} z={10} squareTop focused={t < SK.open} />}
        {joined && settle > 0.9 && picked < 0.999 && <Window kind="calendar" rect={wr} z={11} squareTop={square} focused={!moved || t >= SK.toPill} />}
        {t >= SK.pick && <Window kind="gallery" rect={wr} z={12} squareTop={square} focused opacity={clamp(picked * 1.6)} scale={0.975 + 0.025 * clamp(picked, 0, 1.03)} />}
      </Layer>
      <Layer z={depth(3, 0)}>
        {/* Left stack: three tabs, then four. */}
        {bars > 0 && (
          <div style={{ opacity: bars }}>
            {(!moved || mj < 0.999) && <TabBar zone={ZL} tabs={LEFT} selected={0} z={12} opacity={moved ? 1 - tween(t, SK.tabDrop, SK.tabDrop + 9) : 1} />}
            {moved && <TabBar zone={ZL} tabs={LEFT2} selected={3} z={13} opacity={tween(t, SK.tabDrop, SK.tabDrop + 9)} />}
            {/* Right stack: six tabs, seven with the calendar, six again without the chat. */}
            {t < SK.drop + 10 && <TabBar zone={ZR} tabs={RIGHT} selected={0} z={12} opacity={joined ? 1 - tween(t, SK.drop, SK.drop + 9) : 1} />}
            {joined && t < SK.tabDrop + 10 && (
              <TabBar zone={ZR} tabs={R7} selected={6} z={13} opacity={Math.min(tween(t, SK.drop, SK.drop + 9), moved ? 1 - tween(t, SK.tabDrop, SK.tabDrop + 9) : 1)} hover={hoverTab} closeOpacity={hoverTab !== null ? tween(t, SK.tabPress - 10, SK.tabPress - 5) : 0} lifted={t >= SK.tabLift && t < SK.tabDrop ? 3 : null} />
            )}
            {moved && <TabBar zone={ZR} tabs={RIGHT2} selected={t < SK.pick ? 5 : PICK} z={14} opacity={tween(t, SK.tabDrop, SK.tabDrop + 9)} styleHover={t >= SK.toPill - 9 && t < SK.toPill + 3} />}
          </div>
        )}
        {pills > 0 && (
          <div style={{ opacity: pills, translate: `0 ${(1 - pc) * -5}px` }}>
            <Pill zone={ZL} tabs={LEFT2} selected={3} expansion={0} z={15} />
            <Pill zone={ZR} tabs={RIGHT2} selected={5 + (PICK - 5) * picked} expansion={expansion} z={15} hover={t >= SK.pick - 10 && t < SK.pick + 3 ? PICK : null} styleHover={t >= SK.toBar - 6 && t < SK.toBar + 3} />
          </div>
        )}
      </Layer>
      {/* The window that has just opened, then carried by its title bar. */}
      {t >= SK.open - 1 && !(joined && settle > 0.9) && (
        <Layer z={depth(4, 0) + 30 * cal.lift}>
          <Window kind="calendar" rect={{ ...cal.rect, y: cal.rect.y + (1 - clamp(open)) * 30 }} z={20} focused opacity={clamp(open * 2)} scale={0.9 + 0.1 * clamp(open, 0, 1.06)} lift={cal.lift} tilt={cal.tilt} squareTop={joined && settle > 0.6} />
        </Layer>
      )}
      <Layer z={depth(5, 0)}>
        <Zone t={t} rect={ZL} on={SK.grab + 7} off={crossIn} label="Left Zone" />
        <Zone t={t} rect={ZR} on={crossIn} off={SK.drop} label="Right Zone" />
        <Zone t={t} rect={ZL} on={crossOut} off={SK.tabDrop} label="Left Zone" />
        <SnapPulse t={t} at={SK.drop + 3} rect={ZR} />
        <SnapPulse t={t} at={SK.tabDrop + 2} rect={ZL} />
      </Layer>
      {t >= SK.tabLift && t < SK.tabDrop + 8 && (
        <Layer z={depth(7, 0) + 20 * lift}>
          <Ghost x={p.x} y={p.y} kind="chat" lift={lift || 1} titleOpacity={envelope(t, crossOut, SK.tabDrop, 5, 5)} opacity={t < SK.tabDrop ? clamp(lift * 2) : 1 - tween(t, SK.tabDrop, SK.tabDrop + 7)} />
        </Layer>
      )}
      <Ptr
        x={p.x}
        y={p.y}
        zoom={zoom}
        clicks={[SK.toPill, SK.pick, SK.toBar]}
        opacity={Math.min(tween(t, s + 34, s + 44), 1 - tween(t, s + 332, s + 344, ease.inOutCubic))}
        pressed={Math.max(press(t, SK.grab, SK.drop), press(t, SK.tabPress, SK.tabDrop), press(t, SK.toPill, SK.toPill + 4), press(t, SK.pick, SK.pick + 4), press(t, SK.toBar, SK.toBar + 4))}
      />
    </>
  );
};

/** The pointer path, for the style exploration's cameras (src/explore/film/focus.ts). */
export const stackPointer = ptr;
