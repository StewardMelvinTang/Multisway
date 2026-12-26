import React from "react";
import { clamp, envelope, glide2, lerp, mixRect, S, spr, tween, type K2, type Rect } from "../lib/motion";
import { stackFrame } from "../lib/layout";
import { pillGeometry, pillTabCenter } from "../stage/StackBars";
import { APPS, AppIcon, type Kind } from "../stage/apps";
import { BAR_SPRING, barTabs, StackBar } from "./bars";
import { SnapPulse } from "../studio/kit";
import { BrowserWin, CHAT_LINES, ChatWin, onFrame, STEADY, Win } from "./win";
import { bezier, type ViewKey } from "./camera";
import { carried, pointerPath, type ChapterItem, type HintItem, type PtrKey } from "./kit";
import { depth, Layer, type View } from "./Stage3D";
import { RL, RU, SEAM1, UPPER, zl, Zone } from "./shape";
import { LEFT2 } from "./switch";
import { MOVE_END_RECT } from "./move";
import { ASSISTANT_AT, AssistantWin, FILES_VIEW } from "./files";
import { FRAME } from "./time";
import { bar } from "./timeline";

// Touch (film bars 35 to 38): on a touchscreen Mac a fingertip does what the app's guide, "By touch", describes: a tap on a
// collapsed pill only opens it, at a finger's size; an app dragged out of the pill is lifted into another zone, as with the mouse.
// The pill shrinks a little after the last touch. (No other app is tapped in between, so that there is one thing to follow.)
//
// The scene takes over from Files on its last frame: the folder over the chat at the left, the Assistant with the photograph in its
// message at the upper right, the budget under it, the stacks as tab bars, the camera still on the message. The message is left alone
// for half a second; then the fingertip comes in, and with it the tab bars draw together into closed pills (35:2), which is
// what a finger taps.
//
// Everything that touches sits on an accent of the song: the pill opens on 35:3.5, the finger takes Photos on 36:2, the lower zone
// lights up under it on the push 36:4.5, and it is let go on 37:2, where its window lands with a ring round it. The Assistant stays in
// front above it.
//
// The camera turns towards the pill for the touches, the whole width of the screen in the frame, and stands still while they play; with
// the drag it goes down and turns to the other side, and then out to both displays (displays.tsx).

const u = bar(35);
/** Touch takes the screen over on its bar, where Files ends. */
export const TOUCH_FROM = u;

/** A contact's time on an accent: half a frame before it, so that the first frame that shows the contact is the one nearest to the accent. */
export const onHit = (n: number, beat: number) => bar(n, beat) - FRAME / 2;

const PRESS = onHit(36, 2);
const DROP_AT = onHit(37, 2);
/** Key times (film T). */
export const TK = {
  /** The fingertip comes in. */
  enter: u + 5,
  /** The tab bars become pills: they set out softly and are nine tenths there on the accent 35:2. */
  pills: bar(35, 2) - 7.5,
  /** The song plays this accent 33 ms ahead of the counted 35:3.5: the tap is timed to the sound. */
  tap1: bar(35, 3.5) - 1.49,
  press: PRESS,
  lift: PRESS + 4,
  /** The dragged app is over the lower zone, which lights up. */
  over: onHit(36, 4.5),
  drop: DROP_AT,
  /** The fingertip has left the glass. */
  gone: DROP_AT + 20,
  shrink: bar(37, 3.5),
};

/**
 * The pull out to both displays starts (displays.tsx, `DK.pull`). The camera has been leaving since just after the drop
 * (`TOUCH_VIEW`'s last key), so that it is at its fastest in the pull's middle, before the push into bar 39 (38:4.5).
 */
export const TOUCH_LEAVE = bar(38);

const LEFT_ZONE = zl(SEAM1);
/** The app dragged out of the upper right stack; the stacks after the drop. */
const DRAGGED: Kind = "gallery";
const DRAGGED_AT = UPPER.indexOf(DRAGGED);
const UPPER_AFTER = UPPER.filter((k) => k !== DRAGGED);
const LOWER: Kind[] = ["sheet", DRAGGED];

const SHUT = pillGeometry(RU, UPPER.length, 0);
/** The first tap: on the closed pill, which only opens. A little left of its middle, where no tab's close button comes to lie under the finger as it opens. */
const P1 = { x: SHUT.x + SHUT.width / 2 - 17, y: SHUT.y + SHUT.row / 2 };
const tabAt = (i: number) => {
  const c = pillTabCenter(RU, UPPER.length, i, 1, 1);
  // On the name, clear of the close button at the cell's right end: beside that it looked as if the app were being closed.
  return { x: c.x - 4, y: c.y + 11 };
};
const P3 = tabAt(DRAGGED_AT);
const DROP = { x: RL.x + RL.w / 2, y: RL.y + 104 };

/** The menu bar's app: the Assistant until the drop, then the one that was dragged out. */
export const touchApp = (t: number) => APPS[t < onFrame(TK.drop) ? "assistant" : DRAGGED].app;

export const TOUCH_CAPTION: ChapterItem[] = [{ at: bar(35, 2) - 7, out: TOUCH_LEAVE + 4, word: "Tap and drag", rest: "on a touchscreen Mac" }];

/** The second chip comes as the first has gone, and stays until the app is let go: it says what the hand is doing. */
export const TOUCH_HINTS: HintItem[] = [
  { at: u + 8, out: TK.press - 7, label: "Tap a pill to open it" },
  { at: TK.press + 2, out: TK.drop + 2, label: "Drag an app to another zone" },
];

// ---------------------------------------------------------------- the camera

/** The view Files leaves: where the camera sets out from. */
const FILES_LEFT: Partial<View> = Object.assign({}, ...[...FILES_VIEW].sort((a, b) => a[0] - b[0]).map(([, v]) => v));
/** For the taps: turned towards the pill, the whole width of the screen in the frame, its top edge below the caption. */
const TAPS: Partial<View> = { x: 800, y: 340, zoom: 1.08, rx: 3, ry: -4.5, z: 0, sx: 960, sy: 652 };
/** Down with the drag and turned to the other side: the pill it left and the lower zone, the whole width still in the frame. */
const DRAG: Partial<View> = { x: 760, y: 452, zoom: 1.04, rx: 2.5, ry: 4, z: 0, sx: 960, sy: 700 };
/** After the shrink: most of the screen, a slight turn: the Displays chapter pulls back from here. */
export const TOUCH_REST: Partial<View> = { x: 760, y: 450, zoom: 0.96, rx: 1.5, ry: 3, z: 0, sx: 960, sy: 660 };
export const TOUCH_VIEW: ViewKey[] = [
  // It sets out as the message is complete, so that it is under way as the headline changes.
  [TOUCH_FROM - 4, FILES_LEFT],
  [TK.tap1 - 3, TAPS],
  [TK.press - 4, TAPS],
  // It is still swinging round as the app lands, and comes to rest just after.
  [TK.drop + 10, DRAG],
  // A moment for the result, then one move out to both displays: it starts here, slowly but at once (its end and its curve
  // are the Displays chapter's key, `DISPLAYS_VIEW`), and only gathers speed.
  [TK.drop + 16, DRAG],
];

// ---------------------------------------------------------------- the fingertip

/** How far the fingertip hovers off its target between touches (desk points). */
const OFF = { x: 12, y: 34 };
/** Where it comes in and goes away (fading over the glass, as a fingertip leaves focus above it). */
const ENTER = { x: P1.x + 190, y: P1.y + 250 };
const LEAVE = { x: DROP.x + 150, y: DROP.y + 120 };

const TAPS_PATH = pointerPath([
  [TK.enter, ENTER.x, ENTER.y, true],
  [TK.tap1 - 7, P1.x + OFF.x, P1.y + OFF.y],
  [TK.tap1, P1.x, P1.y, true],
  [TK.tap1 + 3, P1.x, P1.y, true],
  // Off the glass and under the pill as it opens, so that its names can be read, then over and up onto Photos in one stroke.
  [TK.tap1 + 13, P1.x + 40, P1.y + 62],
  [TK.press - 6, P3.x - OFF.x, P3.y + OFF.y],
  [TK.press, P3.x, P3.y, true],
] as PtrKey[]);
const AFTER: K2[] = [
  [TK.drop + 2, DROP.x, DROP.y, true],
  [TK.drop + 9, DROP.x + OFF.x, DROP.y + OFF.y],
  [TK.gone, LEAVE.x, LEAVE.y, true],
];
/** The drag: a moment in the hand (the app has to come free), then across, calmly, and a long settle into the drop. It reaches the lower zone on the accent that lights it. */
const DRAG_EASE = bezier(0.55, 0, 0.25, 1);
const DRAG_FROM = TK.lift + 4;
const DRAG_TO = TK.drop - 5;

export function tipAt(t: number): { x: number; y: number } {
  if (t <= TK.press) return TAPS_PATH.at(t);
  if (t <= DRAG_FROM) return P3;
  if (t < DRAG_TO) {
    const e = DRAG_EASE((t - DRAG_FROM) / (DRAG_TO - DRAG_FROM));
    // A hand's arc: a little bow to the right of the straight line, most in the middle.
    const bow = Math.sin(Math.PI * e) * 22;
    return { x: lerp(P3.x, DROP.x, e) + bow, y: lerp(P3.y, DROP.y, e) };
  }
  if (t <= TK.drop + 2) return DROP;
  return glide2(t, AFTER);
}

/** 1 while the fingertip is on the glass: the last 1.5 T of the approach flattens it, lifting takes 2 T. */
const touching = (t: number, from: number, to: number) => Math.min(clamp((t - (from - 1.5)) / 1.5), 1 - clamp((t - to) / 2));
export const fingerDown = (t: number) => Math.max(touching(t, TK.tap1, TK.tap1 + 3), touching(t, TK.press, TK.drop + 1));

/**
 * The dragged app's icon is held by the fingertip: a short, stiff spring behind it (about 0.6 T, a third of
 * a tab's lag), leaning with its speed, so finger and icon read as one thing.
 */
const held = carried(tipAt, TK.lift, TK.drop, { w: 2.2, z: 0.62, tilt: 0.16, maxTilt: 6 });

/** The fingertip's radius in the air (desk points). */
const TIP = 29;
/**
 * The fingertip: a dark, translucent disc in a strong white rim with a dark line round that, so that it stands out on white, on
 * a tab's blue and on the terminal alike and cannot be taken for the pointer. In the air it is a little larger and its shadow
 * lies off it, softer; on the glass it flattens and darkens and the shadow closes under it. (No backdrop blur: it would not
 * average cleanly over the motion blur's samples.)
 */
const Fingertip: React.FC<{ x: number; y: number; down: number; shown: number }> = ({ x, y, down: d, shown }) => {
  if (shown <= 0.001) return null;
  const r = TIP * (1.05 - 0.15 * d);
  return (
    <div
      style={{
        position: "absolute",
        left: x - r,
        top: y - r,
        width: 2 * r,
        height: 2 * r,
        borderRadius: "50%",
        background: `radial-gradient(circle at 42% 34%, rgba(70,78,96,${0.34 + 0.16 * d}), rgba(22,27,40,${0.46 + 0.16 * d}) 78%)`,
        boxShadow: `inset 0 0 0 ${3.4 + 0.4 * d}px rgba(255,255,255,0.97), 0 0 0 1.25px rgba(16,20,30,${0.42 + 0.1 * d}), ${7 - 6 * d}px ${13 - 11 * d}px ${26 - 17 * d}px rgba(10,14,26,${0.34 - 0.06 * d})`,
        opacity: shown,
        zIndex: 3000,
      }}
    />
  );
};

/** Where the finger lands: one ring in the accent, there at once round the fingertip's rim, that opens by 24 pt and thins out. */
const Ripple: React.FC<{ t: number; at: number; x: number; y: number }> = ({ t, at, x, y }) => {
  const s = t - at;
  if (s <= 0 || s >= 14) return null;
  const p = 1 - (1 - s / 14) ** 3;
  const r = TIP + 1 + 24 * p;
  const o = clamp(s / 0.75) * (1 - tween(s, 4, 14));
  return <div style={{ position: "absolute", left: x - r, top: y - r, width: 2 * r, height: 2 * r, borderRadius: "50%", boxShadow: `inset 0 0 0 ${4.2 - 2.4 * p}px var(--ms-accent, #0088FF)`, opacity: o, zIndex: 2700 }} />;
};

const HELD = 58;
/** The lifted app: its icon alone, resting on the fingertip's upper edge (the lifting icon grows out of its tab, as Overlays/TabLift does). */
const HeldIcon: React.FC<{ x: number; y: number; lift: number; opacity: number }> = ({ x, y, lift, opacity }) =>
  opacity <= 0 ? null : (
    <div style={{ position: "absolute", left: x - HELD / 2, top: y - HELD / 2, width: HELD, height: HELD, opacity, scale: String(0.6 + 0.4 * lift), filter: `drop-shadow(0 ${2 + 5 * clamp(lift)}px ${4 + 8 * clamp(lift)}px rgba(0,0,0,0.36))` }}>
      <AppIcon kind={DRAGGED} size={HELD} />
    </div>
  );
/** How far above the fingertip's centre the held icon's centre is: the disc overlaps it by about 12 pt. */
const HOLD = 43;

// ---------------------------------------------------------------- the screen

/** A window's shadow between resting (`focus` 0) and in front (1), the two that win.tsx draws, at `k` of its strength: so that neither the focus nor a window over another changes it in one frame. */
export const shade = (focus: number, k = 1) =>
  `0 0 0 0.5px rgba(0,0,0,${lerp(0.18, 0.22, focus) * k}), 0 ${lerp(8, 16, focus)}px ${lerp(24, 44, focus)}px rgba(0,0,0,${lerp(0.12, 0.2, focus) * k}), 0 4px 12px rgba(0,0,0,${0.1 * focus * k})`;

/** Touch's scene in the screen's plane. */
export const touchUnder = (t: number, _zoom: number) => {
  const open = t < TK.shrink ? spr(t, TK.tap1, BAR_SPRING.open) : 1 - spr(t, TK.shrink, BAR_SPRING.close);
  const landed = spr(t, onFrame(TK.drop), S.pop);
  const lift = t >= TK.lift ? spr(t, TK.lift, S.pop) : 0;
  // The dragged app's tab closes in the upper pill on the drop; the lower pill opens with it.
  const out = t < TK.drop ? 1 : 1 - spr(t, TK.drop, BAR_SPRING.join);
  const lower = t >= TK.drop + 3 ? spr(t, TK.drop + 3, BAR_SPRING.join) : 0;
  const tip = tipAt(t);
  const h = held(t);
  // The dropped app's window is there, whole and opaque, on the frame of the drop; the shadows follow in a third of a second.
  const dropped = t >= onFrame(TK.drop);
  const settle = tween(t, TK.drop, TK.drop + 10);
  // The tab bars draw together into pills and the windows under them grow up into their room. (It ends exactly on 1.)
  const pill = clamp(1.002 * spr(t, TK.pills, S.soft));
  const framed = (zone: Rect) => mixRect(stackFrame(zone, true), zone, pill);
  const pressing = (at: number, upAt: number) => touching(t, at, upAt);
  return (
    <>
      <Layer z={depth(1, 0)}>
        <ChatWin rect={framed(LEFT_ZONE)} z={10} square={1 - pill} anchor="bottom" list={1} lines={CHAT_LINES} name={1 - pill} />
        <StackBar zone={LEFT_ZONE} tabs={barTabs(LEFT2)} selected={3} style={pill} z={12} />
      </Layer>
      <Layer z={depth(2, 0)}>
        {/* The tap only opens the pill: the Assistant, with the message Files sent, stays in front, and loses the focus to the app that is dropped. */}
        <AssistantWin t={t} rect={framed(RU)} z={11} square={1 - pill} focused={!dropped} cast={shade(1 - settle)} />
        <Win kind="sheet" rect={RL} z={14} content={STEADY.sheet} cast={shade(0, 1 - settle)} />
        {dropped && <Win kind={DRAGGED} rect={RL} z={15} scale={lerp(0.97, 1, landed)} focused cast={shade(settle, settle)} />}
      </Layer>
      <Layer z={depth(8, 0)}>
        <BrowserWin rect={MOVE_END_RECT} z={30} focused={false} />
      </Layer>
      <Layer z={depth(3, 0)}>
        <Zone rect={RL} opacity={envelope(t, TK.over - 1, TK.drop, 6, 6)} />
        <StackBar
          zone={RU}
          tabs={out > 0.001 ? barTabs(UPPER, { [DRAGGED_AT]: clamp(out) }) : barTabs(UPPER_AFTER)}
          selected={ASSISTANT_AT}
          style={pill}
          expansion={open}
          touch={clamp(open)}
          fitCount={t < TK.drop ? UPPER.length : UPPER_AFTER.length}
          hover={t >= TK.press - 2 && t < TK.lift ? DRAGGED_AT : null}
          // It stays as faint as it was while it was carried, until its place has closed: the app is in the other stack now.
          lifted={t >= TK.lift && out > 0.001 ? DRAGGED_AT : null}
          pressed={t >= TK.press - 2 && t < TK.lift ? { index: DRAGGED_AT, amount: pressing(TK.press, TK.lift) } : null}
          z={15}
        />
        {t >= TK.drop + 3 && <StackBar zone={RL} tabs={barTabs(LOWER, { 1: clamp(lower) })} selected={1} style={1} fitCount={2} opacity={clamp(lower * 2)} z={16} />}
      </Layer>
      <Layer z={depth(7, 0)}>
        <SnapPulse t={t} at={onFrame(TK.drop)} rect={RL} />
        <Ripple t={t} at={TK.tap1} x={P1.x} y={P1.y} />
        <Ripple t={t} at={TK.press} x={P3.x} y={P3.y} />
        <Ripple t={t} at={TK.drop} x={DROP.x} y={DROP.y} />
      </Layer>
      {t >= TK.lift && t < TK.drop + 8 && (
        <Layer z={depth(8, 0)}>
          {/* The lifted app sits on the fingertip, where the finger does not hide it, and moves with it. */}
          <div style={{ position: "absolute", left: 0, top: 0, width: 0, height: 0, translate: `${P3.x + h.dx - tip.x}px ${P3.y + h.dy - tip.y}px`, rotate: `${h.tilt}deg`, transformOrigin: `${tip.x}px ${tip.y}px` }}>
            <HeldIcon x={tip.x} y={tip.y - HOLD * clamp(lift, 0, 1.05)} lift={(lift || 1) - 0.45 * tween(t, TK.drop, TK.drop + 5)} opacity={t < TK.drop ? clamp(lift * 2) : 1 - tween(t, TK.drop, TK.drop + 5)} />
          </div>
        </Layer>
      )}
      <Layer z={depth(9, 0)}>
        <Fingertip {...tip} down={fingerDown(t)} shown={Math.min(tween(t, TK.enter, TK.enter + 8), 1 - tween(t, TK.gone - 12, TK.gone))} />
      </Layer>
    </>
  );
};

/** For the sound pass: where the drag's icon is at its fastest (T). */
export const TOUCH_DRAG = { from: DRAG_FROM, to: DRAG_TO };
