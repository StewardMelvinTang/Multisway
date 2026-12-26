import React from "react";
import { clamp, mixRect } from "../lib/motion";
import { stackFrame } from "../lib/layout";
import { pillTabCenter } from "../stage/StackBars";
import { barTabs, StackBar } from "./bars";
import { Ghost, ZoneHighlight } from "../stage/Overlays";
import { APPS, type Kind } from "../stage/apps";
import { arrive, cutAt, depth, DUR, go, Layer, OUT, ptrPath, Slot, SnapPulse, span, type HintItem, type PathKey, Win } from "./kit";
import { LEFT2 } from "./stack";
import { RL, RU, SEAM1, UPPER, zl } from "./shape";
import { laptopY } from "./Stage";
import { deskScale, deskToFrame, rectToFrame, scaleOf, screenOf, type Cam } from "./world";
import { T } from "./timeline";

// 0:47–0:53 — Touch (bars 28–30), forked from src/launch/touch.tsx. The camera is in on the
// MacBook's screen. Its stacks change to the pill style, and a finger does what README, "By touch"
// describes for a touchscreen Mac: a tap on a collapsed pill only opens it, a tap on an app switches
// to it, an app dragged out of the pill is lifted into another zone. The pill shrinks about a second
// after the last touch. The finger is drawn as the old cut's "dot" (a frosted disc).

const u = T.touch;
/** Key times of the chapter (T). */
export const UK = { style: u - 14, tap1: u + 30, tap2: u + 60, press: u + 90, lift: u + 96, drop: u + 132, shrink: u + 160 };

const LEFT_ZONE = zl(SEAM1);
/** The app that is dragged out of the upper right stack (Photos), and the stacks after the drop. */
const DRAGGED: Kind = "gallery";
const DRAGGED_AT = UPPER.indexOf(DRAGGED);
const UPPER_AFTER = UPPER.filter((k) => k !== DRAGGED);
const LOWER: Kind[] = ["sheet", DRAGGED];

const P1 = pillTabCenter(RU, UPPER.length, 2, 0);
const tabAt = (i: number) => {
  const c = pillTabCenter(RU, UPPER.length, i, 1, 1);
  // The finger lands on the right of the tab's title, so the app's icon and name stay in view.
  return { x: c.x + 26, y: c.y + 7 };
};
const P2 = tabAt(1);
const P3 = tabAt(DRAGGED_AT);
const DROP = { x: RL.x + RL.w / 2, y: RL.y + 130 };

/** The menu bar's app once an app has been tapped: Notes, then the window that was dragged out. */
export const touchApp = (t: number) => APPS[t < cutAt(UK.drop) ? "notes" : DRAGGED].app;

export const TOUCH_HINTS: HintItem[] = [
  { at: u + 20, out: u + 82, label: "Tap a pill, then an app." },
  { at: u + 90, out: u + 152, label: "Drag an app to another zone." },
];

// ---------------------------------------------------------------- the fingertip's path

/** How far the fingertip hovers off its target between touches (desk points). */
const OFF = { x: 14, y: 30 };
/**
 * Where the fingertip is before it comes in and after it leaves: over the screen, low and to the
 * right of the first touch and of the drop, so it comes in and goes away by fading over the glass
 * (as a fingertip enters and leaves focus above it) instead of crossing the bezel.
 * Everything of the finger is also clipped to the screen (`Finger`).
 */
const ENTER: [number, number] = [P1.x + 170, P1.y + 230];
const LEAVE: [number, number] = [DROP.x + 190, DROP.y + 170];
/**
 * The fingertip's path (kit.tsx, `ptrPath`): stops where it touches, and between two touches one
 * continuous lift-glide-land through a hover point above the glass (the waypoints), so it never
 * halts in the air. A tap holds the glass 3 T (90 ms); the drag holds 6 T before it moves (a press),
 * then accelerates and settles on the film's curve.
 */
const TIP: PathKey[] = [
  [u + 2, ...ENTER],
  [u + 24, P1.x + OFF.x, P1.y + OFF.y],
  [u + 30, P1.x, P1.y, true],
  [u + 33, P1.x, P1.y, true],
  [u + 46, P2.x + OFF.x, P2.y + OFF.y],
  [u + 60, P2.x, P2.y, true],
  [u + 63, P2.x, P2.y, true],
  [u + 76, P3.x + OFF.x, P3.y + OFF.y],
  [u + 90, P3.x, P3.y, true],
  [u + 98, P3.x, P3.y, true],
  [u + 126, DROP.x, DROP.y, true],
  [u + 134, DROP.x, DROP.y, true],
  [u + 142, DROP.x + OFF.x, DROP.y + OFF.y],
  // It fades away over the glass before the camera pulls back.
  [u + 160, ...LEAVE],
];
export const tipAt = ptrPath(TIP);

/** Contact: the last 1.5 T of the approach flattens the fingertip on the glass; lifting takes 2 T. */
const touching = (t: number, from: number, to: number) => Math.min(go(t, from - 1.5, 1.5), 1 - go(t, to, 2));
/** 1 while the fingertip is on the glass. */
const down = (t: number) => Math.max(touching(t, UK.tap1, UK.tap1 + 3), touching(t, UK.tap2, UK.tap2 + 3), touching(t, UK.press, UK.drop + 2));

function when(from: number, to: number, pred: (t: number) => boolean): number {
  for (let t = from; t <= to; t += 0.5) if (pred(t)) return t;
  return to;
}
/** When the dragged app crosses into the lower zone. */
const crossIn = when(UK.lift, UK.drop, (k) => tipAt(k).y > RL.y + 12);

// ---------------------------------------------------------------- what the screen shows

/**
 * Where the finger lands, the glass answers with one thin flat ring that spreads and fades (20 T),
 * in the accent blue at low alpha: visible on the light windows and on the dark wallpaper, no glow.
 */
const Ripple: React.FC<{ t: number; at: number; x: number; y: number }> = ({ t, at, x, y }) => {
  const s = t - at;
  if (s <= 0 || s >= 20) return null;
  const p = OUT(s / 20);
  const r = 18 + 34 * p;
  const o = go(s, 0, 1.5) * (1 - go(s, 4, 16));
  return <div style={{ position: "absolute", left: x - r, top: y - r, width: 2 * r, height: 2 * r, borderRadius: "50%", boxShadow: `inset 0 0 0 ${1.8 - 0.6 * p}px rgba(61,112,214,0.55)`, opacity: o, zIndex: 2700 }} />;
};

/** The answers to the touches, on frame boundaries (kit.tsx, `cutAt`): Studio.tsx switches the menu bar's app and the Move window's focus at UK.tap2, the same boundary. */
const TAP2_AT = cutAt(UK.tap2);
const DROP_AT = cutAt(UK.drop);
/** Where the dragged app's window starts as it grows out of the lifted icon (Ghost: 44 pt icon at tip - 62 - 6). */
const galleryFrom = () => {
  const tip = tipAt(UK.drop);
  const w = 60;
  const h = (w * RL.h) / RL.w;
  return { x: tip.x - 6 - w / 2, y: tip.y - 62 - 6 - h / 2, w, h };
};

/** The touch chapter on the MacBook's desk (a plain function: see kit.tsx, `Slot`). */
export function touchScene(t: number): React.ReactElement[] {
  // The tab bars turn into pills: one shape each (bars.tsx), the windows growing into the strip.
  const pill = go(t, UK.style + 1, DUR.STEP);
  const pc = pill;
  // A tap answers within a frame of the touch.
  const open = t < UK.shrink ? go(t, UK.tap1 + 0.5, DUR.STEP) : 1 - go(t, UK.shrink, DUR.STEP);
  const upper = mixRect(stackFrame(RU, true), RU, pc);
  const lifting = t >= UK.lift && t < UK.drop;
  const lift = t >= UK.lift ? go(t, UK.lift, DUR.LIFT) : 0;
  const tip = tipAt(t);
  // The dragged app's tab closes in the upper pill; in the lower zone the window grows out of the
  // icon, opaque, over the sheet, and the two form a stack whose pill opens with the new tab.
  const out = 1 - go(t, UK.drop, DUR.STEP);
  const arriving = t >= DROP_AT && t < UK.drop + DUR.LAND;
  const galleryRect = arriving ? arrive(t, UK.drop, galleryFrom(), RL) : RL;
  const lower = go(t, UK.drop + 3, DUR.STEP);
  return [
    <Layer key="L" z={depth(1)}>
      <Slot key="win-chat" z={11}>
        <Win kind="chat" rect={mixRect(stackFrame(LEFT_ZONE, true), LEFT_ZONE, pc)} z={10} square={1 - pc} anchor="bottom" />
      </Slot>
      <Slot key="bar-LEFT2" z={13}>
        <StackBar zone={LEFT_ZONE} tabs={barTabs(LEFT2)} selected={3} style={pc} z={12} />
      </Slot>
    </Layer>,
    <Layer key="R" z={depth(2)}>
      {/* The first tap only opens the pill, so no window of this stack has the focus before the second. */}
      {t < TAP2_AT && (
        <Slot key="win-terminal" z={10}>
          <Win kind="terminal" rect={upper} z={10} square={1 - pc} anchor="bottom" />
        </Slot>
      )}
      {t >= TAP2_AT && (
        <Slot key="win-notes" z={11}>
          <Win kind="notes" rect={upper} z={11} square={1 - pc} anchor="bottom" focused={t < DROP_AT} />
        </Slot>
      )}
      <Slot key="win-sheet" z={14}>
        <Win kind="sheet" rect={RL} z={14} />
      </Slot>
      {t >= DROP_AT && (
        <Slot key={`win-${DRAGGED}`} z={15}>
          <Win kind={DRAGGED} rect={galleryRect} z={15} focused layout={arriving ? { w: RL.w, h: RL.h } : undefined} fit="scale" />
        </Slot>
      )}
      <Slot key="bar-UPPER" z={201}>
        <StackBar
          zone={RU}
          tabs={out > 0 ? barTabs(UPPER, { [DRAGGED_AT]: out }) : barTabs(UPPER_AFTER)}
          selected={t < TAP2_AT ? 2 : 1}
          style={pc}
          expansion={open}
          touch={clamp(open)}
          fitCount={t < UK.drop ? UPPER.length : UPPER_AFTER.length}
          hover={t >= UK.tap2 - 2 && t < UK.tap2 + 7 ? 1 : t >= UK.press - 2 && t < UK.lift ? DRAGGED_AT : null}
          lifted={lifting ? DRAGGED_AT : null}
          pressed={t >= UK.tap2 - 2 && t < UK.tap2 + 6 ? { index: 1, amount: touching(t, UK.tap2, UK.tap2 + 3) } : t >= UK.press - 2 && t < UK.lift ? { index: DRAGGED_AT, amount: touching(t, UK.press, UK.lift) } : null}
          z={15}
        />
      </Slot>
      {t >= UK.drop + 3 && (
        <Slot key="pill-LOWER" z={204}>
          <StackBar zone={RL} tabs={barTabs(LOWER, { 1: lower })} selected={1} style={1} fitCount={2} opacity={go(t, UK.drop + 3, 3)} z={16} />
        </Slot>
      )}
    </Layer>,
    <Layer key="touch-zones" z={depth(5)}>
      <ZoneHighlight rect={RL} opacity={span(t, crossIn, UK.drop, 5, 6) * 0.9} />
      <SnapPulse t={t} at={UK.drop + 2} rect={RL} />
    </Layer>,
    <Layer key="touch-ripples" z={depth(6)}>
      <Ripple t={t} at={UK.tap1} x={P1.x} y={P1.y} />
      <Ripple t={t} at={UK.tap2} x={P2.x} y={P2.y} />
      <Ripple t={t} at={UK.press} x={P3.x} y={P3.y} />
      <Ripple t={t} at={UK.drop} x={DROP.x} y={DROP.y} />
    </Layer>,
    <Layer key="touch-ghost" z={depth(7)}>
      {t >= UK.lift && t < UK.drop + 8 && (
        // The lifted app rides just above the fingertip, where the finger does not hide it.
        <Ghost x={tip.x - 6} y={tip.y - 62} kind={DRAGGED} lift={lift || 1} titleOpacity={span(t, crossIn, UK.drop, 5, 5)} opacity={t < UK.drop ? clamp(lift * 2) : 1 - go(t, UK.drop, DUR.EXIT)} />
      )}
    </Layer>,
  ];
}

// ---------------------------------------------------------------- the finger

/**
 * The fingertip: a translucent grey disc with a white rim and a dark hairline, so it reads on the
 * light windows as well as on the dark wallpaper; in frame space over the MacBook's screen, placed
 * through the world's mapping. In the air it is a little larger and casts a softer, offset shadow;
 * on the glass it flattens (7 % smaller), darkens and its shadow tightens. No backdrop blur: a
 * backdrop filter inside the motion blur's stacked samples does not average cleanly.
 */
export const Finger: React.FC<{ t: number; cam: Cam }> = ({ t, cam }) => {
  // Always mounted, so nothing is unmounted while the film runs; it fades in as it comes over the
  // glass (u + 2 to u + 12) and out as it leaves (u + 142 to u + 152), before it stops moving.
  // The fade-in waits for the camera to land on the screen (28:2.5 = u + 22.5), then takes 5 T,
  // so the finger is whole before the first tap at u + 30.
  const shown = span(t, u + 22.5, u + 142, 5, 10);
  const scr = screenOf("macbook");
  const tip = tipAt(t);
  const { x, y } = deskToFrame(cam, scr, tip.x, laptopY(tip.y));
  const d = down(t);
  // About a fingertip's width: 52 desk points across (11 mm on the MacBook's screen).
  const r = 26 * deskScale(cam, scr) * (1 - 0.07 * d);
  // The screen's lit rectangle in the frame: the finger, its rim and its shadow are interface, so
  // they never draw over the bezel or the keyboard.
  const box = rectToFrame(cam, scr.rect);
  return (
    <div style={{ position: "absolute", left: box.x, top: box.y, width: box.w, height: box.h, borderRadius: scr.radius * scaleOf(cam), overflow: "hidden", pointerEvents: "none" }}>
      <div
        style={{
          position: "absolute",
          left: x - r - box.x,
          top: y - r - box.y,
          width: 2 * r,
          height: 2 * r,
          borderRadius: "50%",
          background: `rgba(52,58,70,${0.2 + 0.14 * d})`,
          boxShadow: `inset 0 0 0 ${2 + 0.5 * d}px rgba(255,255,255,0.92), 0 0 0 1px rgba(20,24,32,0.35), 0 ${8 - 6 * d}px ${20 - 12 * d}px rgba(0,0,0,${0.3 - 0.08 * d})`,
          opacity: shown,
        }}
      />
    </div>
  );
};

/** For the sound pass (read-only): 1 while the fingertip is on the glass, ramping in over its contact (cues.ts: the taps). */
export { down as fingerDown };
